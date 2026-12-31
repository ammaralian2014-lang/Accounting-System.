import 'dart:async';
import 'dart:io' show File;
import 'dart:convert';
import 'dart:math' as math;
import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart' as crypt;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:android_id/android_id.dart';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:file_picker/file_picker.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:thermal_printer_plus/thermal_printer.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:thermal_printer_plus/esc_pos_utils_platform/esc_pos_utils_platform.dart';
import 'printer_connection_settings_page.dart';
import 'bluetooth_sync_service.dart';
import 'bluetooth_sync_page.dart';
import 'bluetooth_sync_admin_pages.dart';
import 'sync_pairing_policy.dart';
import 'device_registry.dart';
import 'device_identity.dart';

Map<String, dynamic> defaultDisplaySettings() => {
  'darkMode': false,
  'headingFontSize': 18.0,
  'bodyFontSize': 14.0,
  'headingColor': '#222222',
  'bodyColor': '#333333',
  'backgroundColor': '#F8F7F4',
};

Color displayColorFromHex(
  dynamic value, {
  Color fallback = const Color(0xFF333333),
}) {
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
  final WidgetStateProperty<Color?>? headingRowColor;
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

const String _activeSessionUsernameKey = 'business_active_session_username_v1';
const String _accountsStorageKey = 'business_account_users_v1';

String _normalizeLocalAccountUsername(dynamic value) =>
    value?.toString().trim().toLowerCase() ?? '';
const String _legacyAccountDataMigratedKey =
    'business_account_legacy_data_migrated_v1';

String _accountScopedStorageKey(String key) {
  final username = authenticatedUsername.value.trim().toLowerCase();
  if (username.isEmpty)
    throw StateError('لا يوجد حساب مسجل الدخول لتحديد مساحة التخزين.');
  return 'account_${Uri.encodeComponent(username)}_$key';
}

const String _savedLoginUsernameKey = 'business_saved_login_username_v1';
const String _rememberLoginKey = 'business_remember_login_v1';
const String _savedLoginPasswordKey = 'business_saved_login_password_v1';
const String _licensePublicKeyB64 = String.fromEnvironment(
  'LICENSE_PUBLIC_KEY_B64',
);
const String _licenseStorageKey = 'business_account_permanent_license_v1';
const String _licenseAppId = 'business_accounting_system';
const FlutterSecureStorage _licenseSecureStorage = FlutterSecureStorage();
final ValueNotifier<bool> permanentLicenseActive = ValueNotifier<bool>(false);

List<int> _decodeBase64UrlBytes(String value) {
  final normalized = value.padRight(
    value.length + ((4 - value.length % 4) % 4),
    '=',
  );
  return base64Url.decode(normalized);
}

Future<bool> _verifyPermanentLicense(String token, String deviceId) async {
  if (_licensePublicKeyB64.isEmpty || deviceId.isEmpty) return false;
  final parts = token.trim().split('.');
  if (parts.length != 3 || parts[0] != 'AMR1') return false;
  try {
    final payloadBytes = _decodeBase64UrlBytes(parts[1]);
    final signatureBytes = _decodeBase64UrlBytes(parts[2]);
    final payload = Map<String, dynamic>.from(
      jsonDecode(utf8.decode(payloadBytes)) as Map,
    );
    if (payload['v'] != 1 ||
        payload['app'] != _licenseAppId ||
        payload['license_type'] != 'permanent' ||
        payload['device_limit'] != 1 ||
        payload['device_id']?.toString() != deviceId ||
        payload['license_id']?.toString().isEmpty != false)
      return false;
    final publicKey = crypt.SimplePublicKey(
      _decodeBase64UrlBytes(_licensePublicKeyB64),
      type: crypt.KeyPairType.ed25519,
    );
    return await crypt.Ed25519().verify(
      payloadBytes,
      signature: crypt.Signature(signatureBytes, publicKey: publicKey),
    );
  } catch (_) {
    return false;
  }
}

const String _trialStartedAtKey = 'business_trial_started_at_utc_v1';
const String _trialSecureRecordKey = 'business_trial_device_record_v1';
final ValueNotifier<bool> trialRecordValid = ValueNotifier<bool>(false);
String _trialDeviceId = '';
const Duration _trialDuration = Duration(days: 7);
const int _trialItemLimit = 10;
const int _trialSaleLimit = 5;
final ValueNotifier<String> authenticatedRole = ValueNotifier<String>(
  'manager',
);
final ValueNotifier<String> authenticatedUsername = ValueNotifier<String>('');
final ValueNotifier<int> authLogoutSignal = ValueNotifier<int>(0);

const Map<int, String> _pagePermissionLabels = {
  0: 'الرئيسية',
  1: 'المشتريات',
  2: 'المخزون',
  6: 'المبيعات',
  7: 'المصاريف',
  8: 'الديون',
  9: 'الصندوق',
  10: 'الجرد',
  11: 'التقارير',
  12: 'العملاء',
  13: 'الموردون',
  14: 'الأصناف',
  15: 'النسخ الاحتياطي',
  16: 'الإعدادات',
  17: 'سندات الصرف',
};
const List<int> _defaultEmployeePages = [0, 1, 2, 6, 7, 8, 9, 12, 13, 14];
bool hasPagePermission(int page) {
  if (authenticatedRole.value == 'manager') return true;
  // Employees always need the restricted Settings entry to pair/sync devices.
  // settingsPage() exposes only Bluetooth sync to employees.
  if (page == 16) return true;
  // Other employee permissions remain controlled by the manager.
  return employeeAllowedPages.value.contains(page);
}

final ValueNotifier<Set<int>> employeeAllowedPages = ValueNotifier<Set<int>>({
  ..._defaultEmployeePages,
});

String _newAccountRecoveryCode() => base64Url.encode(List<int>.generate(16, (_) => math.Random.secure().nextInt(256))).replaceAll('=', '');

String _newPasswordSalt() => List.generate(
  16,
  (_) => math.Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
).join();
String _pbkdf2Digest(String value, String salt, {int iterations = 210000}) {
  // PBKDF2-HMAC-SHA256 with a per-account random salt.
  if (iterations < 1) throw ArgumentError.value(iterations, 'iterations');
  final key = Uint8List.fromList(utf8.encode(value));
  final saltBytes = Uint8List.fromList(
    List.generate(
      salt.length ~/ 2,
      (i) => int.parse(salt.substring(i * 2, i * 2 + 2), radix: 16),
    ),
  );
  final block = Uint8List(saltBytes.length + 4)
    ..setRange(0, saltBytes.length, saltBytes)
    ..setRange(saltBytes.length, saltBytes.length + 4, [0, 0, 0, 1]);
  final hmac = Hmac(sha256, key);
  var u = hmac.convert(block).bytes;
  final result = Uint8List.fromList(u);
  for (var round = 1; round < iterations; round++) {
    u = hmac.convert(u).bytes;
    for (var i = 0; i < result.length; i++) {
      result[i] ^= u[i];
    }
  }
  return base64Url.encode(result);
}

// New account passwords use a stronger work factor. Recovery codes are already
// high-entropy random secrets, so retain the legacy work factor for verification.
String _pbkdf2PasswordWorker(List<String> args) =>
    _pbkdf2Digest(args[0], args[1], iterations: 210000);

// Run the expensive password derivation away from the UI isolate.
Future<String> _passwordDigestAsync(String value, String salt) =>
    compute(_pbkdf2PasswordWorker, [value, salt]);
String _recoveryCodeDigest(String value, String salt) =>
    _pbkdf2Digest(value, salt, iterations: 12000);

// Compare derived secrets without returning early at the first differing byte.
bool _constantTimeEquals(String left, String right) {
  var difference = left.length ^ right.length;
  final length = left.length > right.length ? left.length : right.length;
  for (var i = 0; i < length; i++) {
    final a = i < left.length ? left.codeUnitAt(i) : 0;
    final b = i < right.length ? right.codeUnitAt(i) : 0;
    difference |= a ^ b;
  }
  return difference == 0;
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key, required this.child});
  final Widget child;
  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool _loading = true;
  bool _unlocked = false;
  final _user = TextEditingController();
  final _pass = TextEditingController();
  final _licenseInput = TextEditingController();
  bool _showLoginPass = false;
  bool _rememberLogin = false;
  bool _loginInProgress = false;
  String _deviceId = '';
  bool _activating = false;
  String _licenseMessage = '';
  String _error = '';

  @override
  void initState() {
    super.initState();
    authLogoutSignal.addListener(_externalLogout);
    _loadAuth();
  }

  Future<void> _loadAuth() async {
    final prefs = await SharedPreferences.getInstance();
    // تهيئة مساحة العمل العامة قبل فحص الحسابات حتى لا يُمسح حساب المدير
    // الذي ينشئه المستخدم بعد شاشة الإعداد الأولى.
    const blankWorkspaceKey = 'business_accounting_blank_workspace_v1';
    if (prefs.getBool(blankWorkspaceKey) != true) {
      final trialStartedAt = prefs.getString(_trialStartedAtKey);
      await prefs.clear();
      if (trialStartedAt != null) {
        await prefs.setString(_trialStartedAtKey, trialStartedAt);
      }
      await prefs.setBool(blankWorkspaceKey, true);
    }
    try {
      _deviceId = (await const AndroidId().getId())?.trim() ?? '';
    } catch (_) {
      _deviceId = '';
    }
    _trialDeviceId = _deviceId;
    await _initializeLocalTrialRecord(prefs);
    final savedLicense = await _licenseSecureStorage.read(
      key: _licenseStorageKey,
    );
    final validLicense =
        savedLicense != null &&
        await _verifyPermanentLicense(savedLicense, _deviceId);
    permanentLicenseActive.value = validLicense;
    if (savedLicense != null && !validLicense) {
      await _licenseSecureStorage.delete(key: _licenseStorageKey);
    }
    final savedUsername = prefs.getString(_savedLoginUsernameKey) ?? '';
    final rememberLogin = prefs.getBool(_rememberLoginKey) ?? false;
    final savedPassword = rememberLogin
        ? await _licenseSecureStorage.read(key: _savedLoginPasswordKey)
        : null;
    final activeSessionUsername =
        (await _licenseSecureStorage.read(key: _activeSessionUsernameKey))
            ?.trim()
            .toLowerCase() ??
        '';
    Map<String, dynamic>? activeAccount;
    if (activeSessionUsername.isNotEmpty) {
      final accounts = await _accounts();
      final matches = accounts.where((account) =>
          _normalizeLocalAccountUsername(account['username']) ==
          activeSessionUsername).toList();
      if (matches.length == 1 && matches.single['active'] != false) {
        activeAccount = matches.single;
      } else {
        await _licenseSecureStorage.delete(key: _activeSessionUsernameKey);
      }
    }
    if (!mounted) return;
    if (activeAccount != null) {
      authenticatedRole.value = activeAccount['role']?.toString() ?? 'employee';
      authenticatedUsername.value = activeSessionUsername;
      final rawPermissions = activeAccount['permissions'];
      employeeAllowedPages.value = rawPermissions is List
          ? rawPermissions
                .map((e) => int.tryParse(e.toString()))
                .whereType<int>()
                .toSet()
          : (authenticatedRole.value == 'manager'
                ? _pagePermissionLabels.keys.toSet()
                : {..._defaultEmployeePages});
    }
    setState(() {
      _user.text = savedUsername.isNotEmpty
          ? savedUsername
          : activeSessionUsername;
      _pass.text = savedPassword ?? '';
      _rememberLogin = rememberLogin;
      _unlocked = activeAccount != null;
      _loading = false;
    });
  }

  Future<void> _initializeLocalTrialRecord(SharedPreferences prefs) async {
    trialRecordValid.value = false;
    if (_deviceId.isEmpty) return;

    try {
      final stored = await _licenseSecureStorage.read(
        key: _trialSecureRecordKey,
      );
      if (stored != null && stored.isNotEmpty) {
        final record = Map<String, dynamic>.from(jsonDecode(stored) as Map);
        final recordedDevice = record['device_id']?.toString() ?? '';
        final startedAt = record['started_at']?.toString() ?? '';
        final parsedStart = DateTime.tryParse(startedAt)?.toUtc();
        if (record['version'] != 1 ||
            recordedDevice != _deviceId ||
            parsedStart == null) {
          // لا ننشئ تجربة جديدة عند وجود سجل غير صالح أو تابع لجهاز آخر.
          return;
        }
        await prefs.setString(
          _trialStartedAtKey,
          parsedStart.toIso8601String(),
        );
        trialRecordValid.value = true;
        return;
      }

      // ترحيل تاريخ التجربة القديم إلى التخزين الآمن دون تمديد المدة.
      final legacyStart = DateTime.tryParse(
        prefs.getString(_trialStartedAtKey) ?? '',
      )?.toUtc();
      final startedAt = legacyStart ?? DateTime.now().toUtc();
      final record = jsonEncode({
        'version': 1,
        'device_id': _deviceId,
        'started_at': startedAt.toIso8601String(),
      });
      await _licenseSecureStorage.write(
        key: _trialSecureRecordKey,
        value: record,
      );
      final verified = await _licenseSecureStorage.read(
        key: _trialSecureRecordKey,
      );
      if (verified != record) return;
      await prefs.setString(
        _trialStartedAtKey,
        startedAt.toIso8601String(),
      );
      trialRecordValid.value = true;
    } catch (error, stackTrace) {
      debugPrint('Initializing local trial record failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      trialRecordValid.value = false;
    }
  }

  Future<List<Map<String, dynamic>>> _accounts() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_accountsStorageKey) ?? [];
    return raw
        .map((e) {
          try {
            return Map<String, dynamic>.from(jsonDecode(e));
          } catch (_) {
            return <String, dynamic>{};
          }
        })
        .where((e) => e.isNotEmpty)
        .toList();
  }

  Future<bool> _saveAccounts(List<Map<String, dynamic>> accounts) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return await prefs.setStringList(
        _accountsStorageKey,
        accounts.map(jsonEncode).toList(),
      );
    } catch (error, stackTrace) {
      debugPrint('Saving local accounts failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      return false;
    }
  }

  Future<void> _activateLicense() async {
    if (_deviceId.isEmpty) {
      setState(
        () => _licenseMessage =
            'تعذر قراءة معرّف هذا الجهاز. تحقق من تثبيت التطبيق على Android.',
      );
      return;
    }
    final token = _licenseInput.text.trim();
    if (token.isEmpty) {
      setState(() => _licenseMessage = 'أدخل رمز التنشيط أولاً.');
      return;
    }
    setState(() {
      _activating = true;
      _licenseMessage = '';
    });
    final valid = await _verifyPermanentLicense(token, _deviceId);
    if (valid) {
      await _licenseSecureStorage.write(key: _licenseStorageKey, value: token);
      permanentLicenseActive.value = true;
    }
    if (!mounted) return;
    setState(() {
      _activating = false;
      _licenseMessage = valid
          ? 'تم تفعيل النسخة الدائمة على هذا الجهاز بنجاح.'
          : (_licensePublicKeyB64.isEmpty
                ? 'لم يُضبط المفتاح العام في إعدادات البناء بعد.'
                : 'رمز التنشيط غير صحيح أو لا يخص هذا الجهاز.');
      if (valid) _licenseInput.clear();
    });
  }

  Future<void> _copyDeviceId() async {
    if (_deviceId.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: _deviceId));
    if (mounted)
      setState(
        () => _licenseMessage =
            'تم نسخ معرّف الجهاز. أرسله لمسؤول إصدار التراخيص.',
      );
  }

  Future<void> _openCreateAccountFlow() async {
    if (!mounted) return;
    try {
      await _showCreateAccountOptionsDialog();
    } catch (error, stackTrace) {
      debugPrint('Create account flow failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (mounted) {
        setState(() {
          _error = 'تعذر فتح إنشاء الحساب. أغلق الرسالة وحاول مجدداً.';
        });
      }
    }
  }

  Future<void> _showCreateAccountOptionsDialog() async {
    final selected = await showDialog<String>(
      context: context,
      useRootNavigator: true,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('اختر نوع الحساب'),
          content: const Text('ما نوع الحساب الذي تريد إنشاءه؟'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, 'manager'),
              child: const Text('مدير'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, 'employee'),
              child: const Text('موظف'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
          ],
        ),
      ),
    );

    if (!mounted || selected == null) return;
    if (selected == 'manager') {
      await _showCreateManagerAccountDialog();
    } else if (selected == 'employee') {
      await _showCreateEmployeeAccountDialog();
    }
  }

  Future<void> _showCreateEmployeeAccountDialog() async {
    final u = TextEditingController(),
        p = TextEditingController(),
        c = TextEditingController();
    final key = GlobalKey<FormState>();
    final created = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إنشاء حساب موظف'),
          content: Form(
            key: key,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: u,
                  decoration: const InputDecoration(labelText: 'اسم المستخدم'),
                  textDirection: TextDirection.ltr,
                  autocorrect: false,
                  enableSuggestions: false,
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'أدخل اسم المستخدم'
                      : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: p,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'كلمة المرور'),
                  validator: (v) => v == null || v.length < 6
                      ? 'كلمة المرور 6 أحرف على الأقل'
                      : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: c,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'تأكيد كلمة المرور',
                  ),
                  validator: (v) =>
                      v != p.text ? 'كلمتا المرور غير متطابقتين' : null,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                if (key.currentState?.validate() == true)
                  Navigator.pop(ctx, {
                    'u': u.text.trim().toLowerCase(),
                    'p': p.text,
                  });
              },
              child: const Text('إنشاء الحساب'),
            ),
          ],
        ),
      ),
    );
    if (created != null) {
      final username = created['u']!, accounts = await _accounts();
      if (accounts.any(
        (a) => _normalizeLocalAccountUsername(a['username']) == username,
      )) {
        if (mounted)
          setState(() => _error = 'هذا الاسم مستخدم من قبل، اختر اسماً آخر.');
      } else {
        final salt = _newPasswordSalt(), random = math.Random.secure();
        final accountId = base64Url
            .encode(List<int>.generate(24, (_) => random.nextInt(256)))
            .replaceAll('=', '');
        final saved = await _saveAccounts([
          ...accounts,
          {
            'username': username,
            'passwordSalt': salt,
            'passwordHash': await _passwordDigestAsync(created['p']!, salt),
            'role': 'employee',
            'active': true,
            'accountId': accountId,
            'permissions': [..._defaultEmployeePages],
            'enrollmentPending': true,
          },
        ]);
        if (!saved) {
          if (mounted) setState(() => _error = 'فشل إنشاء الحساب، يرجى المحاولة مرة أخرى.');
          u.dispose();
          p.dispose();
          c.dispose();
          return;
        }
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_savedLoginUsernameKey, username);
        await prefs.setBool(_rememberLoginKey, false);
        await _licenseSecureStorage.delete(key: _savedLoginPasswordKey);
        await _licenseSecureStorage.write(
          key: _activeSessionUsernameKey,
          value: username,
        );
        if (mounted) {
          setState(() => _unlocked = true);
          authenticatedRole.value = 'employee';
          authenticatedUsername.value = username;
          employeeAllowedPages.value = {..._defaultEmployeePages};
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'تم إنشاء الحساب بنجاح. اتصل بجهاز المدير ليعتمد انضمامك إلى الشركة.',
              ),
            ),
          );
        }
      }
    }
    u.dispose();
    p.dispose();
    c.dispose();
  }

  Future<void> _showCreateManagerAccountDialog() async {
    final usernameController = TextEditingController();
    final passwordController = TextEditingController();
    final confirmController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final created = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إنشاء حساب مدير جديد'),
          content: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: usernameController,
                  decoration: const InputDecoration(labelText: 'اسم المستخدم'),
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.left,
                  autocorrect: false,
                  enableSuggestions: false,
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'أدخل اسم المستخدم'
                      : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: passwordController,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'كلمة المرور'),
                  validator: (value) => value == null || value.length < 6
                      ? 'كلمة المرور 6 أحرف على الأقل'
                      : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: confirmController,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'تأكيد كلمة المرور',
                  ),
                  validator: (value) => value != passwordController.text
                      ? 'كلمتا المرور غير متطابقتين'
                      : null,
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
                if (formKey.currentState?.validate() != true) return;
                Navigator.pop(dialogContext, {
                  'username': usernameController.text.trim().toLowerCase(),
                  'password': passwordController.text,
                });
              },
              child: const Text('إنشاء'),
            ),
          ],
        ),
      ),
    );
    if (created == null) {
      usernameController.dispose();
      passwordController.dispose();
      confirmController.dispose();
      return;
    }
    final accounts = await _accounts();
    final username = created['username']!;
    if (accounts.any(
      (account) => _normalizeLocalAccountUsername(account['username']) == username,
    )) {
      if (mounted)
        setState(() => _error = 'هذا الاسم مستخدم من قبل، اختر اسماً آخر.');
    } else {
      final salt = _newPasswordSalt();
      final recoveryCode = _newAccountRecoveryCode();
      final recoverySalt = _newPasswordSalt();
      final account = <String, dynamic>{
        'username': username, 'passwordSalt': salt,
        'passwordHash': await _passwordDigestAsync(created['password']!, salt),
        'recoveryCodeSalt': recoverySalt,
        'recoveryCodeHash': _recoveryCodeDigest(recoveryCode, recoverySalt),
        'role': 'manager', 'active': true, 'workspaceId': 'workspace_$username',
      };
      final saved = await _saveAccounts([...accounts, account]);
      if (!saved) {
        if (mounted) setState(() => _error = 'فشل إنشاء الحساب، يرجى المحاولة مرة أخرى.');
      } else if (mounted) await showDialog<void>(context: context, barrierDismissible: false, builder: (ctx) => AlertDialog(
        title: const Text('رمز استرداد الحساب'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('احتفظ بهذا الرمز خارج الهاتف. ستحتاجه عند نسيان كلمة المرور أو استعادة الحساب على هاتف جديد. لن نتمكن من عرضه مرة أخرى.'),
          const SizedBox(height: 12), SelectableText(recoveryCode, textDirection: TextDirection.ltr, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          OutlinedButton.icon(onPressed: () => Clipboard.setData(ClipboardData(text: recoveryCode)), icon: const Icon(Icons.copy), label: const Text('نسخ الرمز')),
        ]), actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('احتفظت بالرمز'))],
      ));
      if (saved && mounted) {
        setState(() {
          _user.text = username;
          _pass.clear();
          _error = 'تم إنشاء الحساب بنجاح. أدخل كلمة المرور لتسجيل الدخول.';
        });
      }
    }
    usernameController.dispose();
    passwordController.dispose();
    confirmController.dispose();
  }

  Future<void> _login({bool freeTrial = false}) async {
    if (_loginInProgress) return;
    _loginInProgress = true;
    try {
      if (!permanentLicenseActive.value && !freeTrial) {
        if (mounted) {
          setState(() => _error = 'أدخل رمز التنشيط أو جرّب النسخة التجريبية.');
        }
        return;
      }
      final username = _normalizeLocalAccountUsername(_user.text);
      if (username.isEmpty) {
        if (mounted) setState(() => _error = 'أدخل اسم المستخدم.');
        return;
      }

      // Local, per-account throttling. This is a temporary delay, not a
      // permanent account lock; it remains fully offline.
      final prefs = await SharedPreferences.getInstance();
      final throttleId = sha256.convert(utf8.encode(username)).toString();
      final attemptsKey = 'local_login_failed_attempts_$throttleId';
      final blockedUntilKey = 'local_login_blocked_until_$throttleId';
      final attempts = prefs.getInt(attemptsKey) ?? 0;
      final blockedUntil = prefs.getInt(blockedUntilKey) ?? 0;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (blockedUntil > now) {
        final seconds = ((blockedUntil - now) / 1000).ceil();
        if (mounted) {
          setState(() => _error =
              'محاولات دخول كثيرة. انتظر $seconds ثانية ثم حاول مجدداً.');
        }
        return;
      }

      final accounts = await _accounts();
      final matchingAccounts = accounts
          .where((candidate) =>
              _normalizeLocalAccountUsername(candidate['username']) == username)
          .toList();
      if (matchingAccounts.length > 1) {
        if (mounted) {
          setState(() => _error =
              'يوجد أكثر من حساب محلي بالاسم نفسه. افتح إدارة الحسابات المحلية لحل التعارض قبل تسجيل الدخول.');
        }
        return;
      }
      Map<String, dynamic>? account = matchingAccounts.isEmpty
          ? null
          : matchingAccounts.single;
      if (account?['active'] == false) account = null;
      final salt = account?['passwordSalt']?.toString() ?? '';
      if (account == null ||
          salt.isEmpty ||
          !_constantTimeEquals(account['passwordHash']?.toString() ?? '', await _passwordDigestAsync(_pass.text, salt))) {
        if (account != null) {
          final nextAttempts = attempts + 1;
          if (nextAttempts >= 5) {
            final lockLevel = (nextAttempts - 5).clamp(0, 5).toInt();
            final delaySeconds = (30 * (1 << lockLevel)).clamp(30, 900).toInt();
            await prefs.setInt(attemptsKey, nextAttempts);
            await prefs.setInt(
              blockedUntilKey,
              DateTime.now().millisecondsSinceEpoch + delaySeconds * 1000,
            );
            if (mounted) {
              setState(() => _error =
                  'كلمة المرور غير صحيحة. تم إيقاف المحاولات مؤقتاً لمدة $delaySeconds ثانية.');
            }
            return;
          }
          await prefs.setInt(attemptsKey, nextAttempts);
        }
        if (mounted) setState(() => _error = 'اسم المستخدم أو كلمة المرور غير صحيحة.');
        return;
      }

      // A successful login clears only this account's consecutive failures.
      await prefs.remove(attemptsKey);
      await prefs.remove(blockedUntilKey);
      if (!mounted) return;
      final password = _pass.text;
      await prefs.setString(_savedLoginUsernameKey, username);
      await prefs.setBool(_rememberLoginKey, _rememberLogin);
      await _licenseSecureStorage.write(
        key: _activeSessionUsernameKey,
        value: username,
      );
      if (_rememberLogin) {
        await _licenseSecureStorage.write(
          key: _savedLoginPasswordKey,
          value: password,
        );
      } else {
        await _licenseSecureStorage.delete(key: _savedLoginPasswordKey);
      }
      setState(() {
        _unlocked = true;
        _error = '';
        if (!_rememberLogin) _pass.clear();
      });
      authenticatedRole.value = account['role']?.toString() ?? 'employee';
      authenticatedUsername.value = username;
      final rawPermissions = account['permissions'];
      employeeAllowedPages.value = rawPermissions is List
          ? rawPermissions
                .map((e) => int.tryParse(e.toString()))
                .whereType<int>()
                .toSet()
          : (authenticatedRole.value == 'manager'
                ? _pagePermissionLabels.keys.toSet()
                : {..._defaultEmployeePages});
    } finally {
      _loginInProgress = false;
    }
  }

  Future<void> _recoverLocalManagerPassword() async {
    final usernameController = TextEditingController(text: _user.text.trim());
    final code = TextEditingController();
    final first = TextEditingController();
    final second = TextEditingController();
    final values = await showDialog<List<String>>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('استرداد كلمة مرور المدير'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: usernameController,
                  textDirection: TextDirection.ltr,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                    labelText: 'اسم الحساب الذي نسيت كلمة مروره',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: code,
                  textDirection: TextDirection.ltr,
                  textCapitalization: TextCapitalization.none,
                  autocorrect: false,
                  enableSuggestions: false,
                  keyboardType: TextInputType.visiblePassword,
                  decoration: const InputDecoration(
                    labelText: 'رمز استرداد الحساب',
                  ),
                ),
                TextField(
                  controller: first,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'كلمة المرور الجديدة',
                  ),
                ),
                TextField(
                  controller: second,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'تأكيد كلمة المرور',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, [
                usernameController.text,
                code.text,
                first.text,
                second.text,
              ]),
              child: const Text('إعادة التعيين'),
            ),
          ],
        ),
      ),
    );
    if (values == null) {
      usernameController.dispose();
      code.dispose();
      first.dispose();
      second.dispose();
      return;
    }

    final username = _normalizeLocalAccountUsername(values[0]);
    final accounts = await _accounts();
    final matches = accounts.where((account) =>
        _normalizeLocalAccountUsername(account['username']) == username &&
        account['role']?.toString() == 'manager').toList();
    if (username.isEmpty) {
      if (mounted) setState(() => _error = 'أدخل اسم الحساب أولاً.');
    } else if (matches.length != 1) {
      if (mounted) {
        setState(() => _error = matches.isEmpty
            ? 'لم يتم العثور على حساب مدير بهذا الاسم على هذا الجهاز.'
            : 'يوجد أكثر من حساب مدير بهذا الاسم؛ تعذر تحديد الحساب الصحيح.');
      }
    } else {
      final account = matches.single;
      final salt = account['recoveryCodeSalt']?.toString() ?? '';
      final hash = account['recoveryCodeHash']?.toString() ?? '';
      // Base64URL uses '-' and '_' as valid characters. Remove whitespace only.
      final enteredCode = values[1].replaceAll(RegExp(r'\s'), '');
      if (salt.isEmpty ||
          hash.isEmpty ||
          !_constantTimeEquals(hash, _recoveryCodeDigest(enteredCode, salt))) {
        if (mounted) {
          setState(() => _error =
              'رمز الاسترداد غير صحيح أو غير مُعدّ لهذا الحساب.');
        }
      } else if (values[2].length < 6 || values[2] != values[3]) {
        if (mounted) {
          setState(() => _error =
              'كلمة المرور يجب أن تكون 6 أحرف على الأقل ومتطابقة.');
        }
      } else {
        final newSalt = _newPasswordSalt();
        final newRecoveryCode = _newAccountRecoveryCode();
        final newRecoverySalt = _newPasswordSalt();
        account['passwordSalt'] = newSalt;
        account['passwordHash'] = await _passwordDigestAsync(values[2], newSalt);
        // Rotate the recovery code after every successful local recovery.
        account['recoveryCodeSalt'] = newRecoverySalt;
        account['recoveryCodeHash'] =
            _recoveryCodeDigest(newRecoveryCode, newRecoverySalt);
        final saved = await _saveAccounts(accounts);
        if (!saved) {
          if (mounted) {
            setState(() => _error =
                'تعذر حفظ كلمة المرور الجديدة. لم يتم تأكيد تغييرها.');
          }
        } else {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setBool(_rememberLoginKey, false);
          // The new recovery code is already saved. A secure-storage cleanup
          // failure must not prevent showing that one-time code to the user.
          try {
            await _licenseSecureStorage.delete(key: _savedLoginPasswordKey);
          } catch (_) {
            // Login remembering is disabled; stale saved credentials are ignored.
          }
          if (mounted) {
            setState(() {
              _user.text = username;
              _pass.clear();
              _rememberLogin = false;
              _error = 'تم تغيير كلمة المرور ورمز الاسترداد. سجّل الدخول بالكلمة الجديدة.';
            });
            await showDialog<void>(
              context: context,
              barrierDismissible: false,
              builder: (ctx) => AlertDialog(
                title: const Text('رمز استرداد جديد'),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('تم إبطال الرمز السابق. احفظ هذا الرمز الجديد خارج الهاتف؛ لن نتمكن من عرضه مرة أخرى.'),
                    const SizedBox(height: 12),
                    SelectableText(
                      newRecoveryCode,
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => Clipboard.setData(ClipboardData(text: newRecoveryCode)),
                      icon: const Icon(Icons.copy),
                      label: const Text('نسخ الرمز'),
                    ),
                  ],
                ),
                actions: [
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('احتفظت بالرمز'),
                  ),
                ],
              ),
            );
          }
        }
      }
    }
    usernameController.dispose();
    code.dispose();
    first.dispose();
    second.dispose();
  }

  Future<void> _restoreAccountBackupBeforeLogin() async {
    try {
      final picked = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['json'], withData: true);
      if (picked == null || picked.files.single.bytes == null) return;
      final value = jsonDecode(utf8.decode(picked.files.single.bytes!));
      if (value is! Map || value['app'] != 'business_accounting_system' || value['data'] is! Map || value['settings'] is! Map || value['accounts'] is! List) { setState(() => _error = 'الملف لا يحتوي نسخة احتياطية حديثة مع حسابات.'); return; }
      final backup = Map<String, dynamic>.from(value), version = backup['formatVersion'] is int ? backup['formatVersion'] as int : 0;
      if (version < 8) { setState(() => _error = 'هذه نسخة قديمة لا تتضمن بيانات استرداد الحساب.'); return; }
      final supplied = backup['integritySha256']?.toString() ?? '', canonical = Map<String, dynamic>.from(backup)..remove('integritySha256');
      if (supplied.isEmpty || sha256.convert(utf8.encode(jsonEncode(canonical))).toString() != supplied) { setState(() => _error = 'فشل التحقق من سلامة النسخة؛ لم تتغير البيانات.'); return; }
      final accounts = (backup['accounts'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      final username = backup['accountUsername']?.toString().trim().toLowerCase() ?? '';
      final managerIndex = accounts.indexWhere((a) => a['role']?.toString() == 'manager' && a['username']?.toString().trim().toLowerCase() == username);
      if (username.isEmpty || managerIndex < 0) { setState(() => _error = 'لم يُعثر على حساب المدير داخل النسخة.'); return; }
      final manager = accounts[managerIndex], workspace = manager['workspaceId']?.toString().trim() ?? '';
      if (workspace.isEmpty) { setState(() => _error = 'معرّف مساحة العمل في النسخة غير صالح.'); return; }
      final code = TextEditingController(), pass = TextEditingController(), confirm = TextEditingController();
      final entered = await showDialog<List<String>>(context: context, barrierDismissible: false, builder: (ctx) => AlertDialog(
        title: const Text('استعادة الحساب على هذا الهاتف'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('الحساب: $username', textDirection: TextDirection.ltr),
          TextField(controller: code, decoration: const InputDecoration(labelText: 'رمز استرداد الحساب'), textDirection: TextDirection.ltr),
          TextField(controller: pass, obscureText: true, decoration: const InputDecoration(labelText: 'كلمة مرور جديدة')),
          TextField(controller: confirm, obscureText: true, decoration: const InputDecoration(labelText: 'تأكيد كلمة المرور')),
        ])),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(ctx, [code.text, pass.text, confirm.text]), child: const Text('استعادة'))],
      ));
      if (entered == null) { code.dispose(); pass.dispose(); confirm.dispose(); return; }
      final rs = manager['recoveryCodeSalt']?.toString() ?? '', rh = manager['recoveryCodeHash']?.toString() ?? '';
      // Base64URL recovery codes may contain '-' and '_'; remove whitespace only.
      final normalized = entered[0].replaceAll(RegExp(r'\s'), '');
      if (rs.isEmpty || rh.isEmpty || !_constantTimeEquals(rh, _recoveryCodeDigest(normalized, rs))) { setState(() => _error = 'رمز الاسترداد غير صحيح.'); code.dispose(); pass.dispose(); confirm.dispose(); return; }
      if (entered[1].length < 6 || entered[1] != entered[2]) { setState(() => _error = 'كلمة المرور الجديدة غير صالحة أو غير متطابقة.'); code.dispose(); pass.dispose(); confirm.dispose(); return; }
      final records = Map<String, dynamic>.from(backup['data'] as Map);
      for (final entry in records.entries) { if (entry.value is! List || !(entry.value as List).every((row) => row is Map)) { setState(() => _error = 'قسم بيانات غير صالح في النسخة: ${entry.key}'); code.dispose(); pass.dispose(); confirm.dispose(); return; } }
      final salt = _newPasswordSalt();
      final newRecoveryCode = _newAccountRecoveryCode();
      final newRecoverySalt = _newPasswordSalt();
      manager['passwordSalt'] = salt;
      manager['passwordHash'] = await _passwordDigestAsync(entered[1], salt);
      // A restored recovery code is single-use; issue a fresh code on this device.
      manager['recoveryCodeSalt'] = newRecoverySalt;
      manager['recoveryCodeHash'] =
          _recoveryCodeDigest(newRecoveryCode, newRecoverySalt);
      final imported = accounts.where((a) => (a['role']?.toString() == 'manager' && a['username']?.toString().trim().toLowerCase() == username) || (a['role']?.toString() == 'employee' && a['managerUsername']?.toString().trim().toLowerCase() == username && a['workspaceId']?.toString().trim() == workspace)).toList();
      final prefs = await SharedPreferences.getInstance();
      final existing = await _accounts();
      for (final incoming in imported) {
        final incomingName = incoming['username']?.toString().trim().toLowerCase() ?? '';
        final existingIndex = existing.indexWhere((a) => a['username']?.toString().trim().toLowerCase() == incomingName);
        if (existingIndex >= 0) {
          final old = existing[existingIndex];
          final sameManager = old['role']?.toString() == 'manager'
              ? old['workspaceId']?.toString().trim() == workspace
              : old['role']?.toString() == 'employee' && old['managerUsername']?.toString().trim().toLowerCase() == username && old['workspaceId']?.toString().trim() == workspace;
          if (!sameManager) { setState(() => _error = 'يوجد حساب آخر بالاسم نفسه على هذا الهاتف؛ لم تُستبدل أي حسابات أخرى.'); code.dispose(); pass.dispose(); confirm.dispose(); return; }
          existing[existingIndex] = incoming;
        } else { existing.add(incoming); }
      }
      final prefix = 'account_${Uri.encodeComponent(username)}_';
      final settingsKey = '${prefix}app_settings';
      final keysToUpdate = <String>[
        _accountsStorageKey,
        ...records.keys.map((key) => '$prefix$key'),
        settingsKey,
        _savedLoginUsernameKey,
        _rememberLoginKey,
      ];
      // Keep the previous values so a failed write can be rolled back.
      final previousValues = <String, Object?>{
        for (final key in keysToUpdate) key: prefs.get(key),
      };
      Future<bool> restorePreviousValues() async {
        var restored = true;
        for (final entry in previousValues.entries) {
          final value = entry.value;
          bool ok;
          if (value == null) {
            ok = await prefs.remove(entry.key);
          } else if (value is String) {
            ok = await prefs.setString(entry.key, value);
          } else if (value is bool) {
            ok = await prefs.setBool(entry.key, value);
          } else if (value is int) {
            ok = await prefs.setInt(entry.key, value);
          } else if (value is double) {
            ok = await prefs.setDouble(entry.key, value);
          } else if (value is List<String>) {
            ok = await prefs.setStringList(entry.key, value);
          } else {
            ok = false;
          }
          restored = restored && ok;
        }
        return restored;
      }

      try {
        if (!await prefs.setStringList(
          _accountsStorageKey,
          existing.map(jsonEncode).toList(),
        )) {
          throw StateError('تعذر حفظ حسابات النسخة.');
        }
        for (final entry in records.entries) {
          if (!await prefs.setString(
            '$prefix${entry.key}',
            jsonEncode(entry.value),
          )) {
            throw StateError('تعذر حفظ بيانات النسخة: ${entry.key}');
          }
        }
        if (!await prefs.setString(
          settingsKey,
          jsonEncode(Map<String, dynamic>.from(backup['settings'] as Map)),
        )) {
          throw StateError('تعذر حفظ إعدادات النسخة.');
        }
        if (!await prefs.setString(_savedLoginUsernameKey, username) ||
            !await prefs.setBool(_rememberLoginKey, false)) {
          throw StateError('تعذر تحديث إعدادات تسجيل الدخول.');
        }
      } catch (_) {
        final rolledBack = await restorePreviousValues();
        throw StateError(
          rolledBack
              ? 'فشلت الكتابة وتمت إعادة البيانات السابقة.'
              : 'فشلت الكتابة وتعذر تأكيد استعادة جميع البيانات السابقة.',
        );
      }
      // Restore is committed and the rotated code is ready to display.
      // Do not let a secure-storage cleanup failure hide the only copy of it.
      try {
        await _licenseSecureStorage.delete(key: _savedLoginPasswordKey);
      } catch (_) {
        // Login remembering is disabled; stale saved credentials are ignored.
      }
      if (mounted) {
        setState(() {
          _user.text = username;
          _pass.clear();
          _rememberLogin = false;
          _error = 'تمت استعادة الحساب والبيانات وتغيير رمز الاسترداد. أدخل كلمة المرور الجديدة لتسجيل الدخول.';
        });
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: const Text('رمز استرداد جديد'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('تم إبطال الرمز الموجود في النسخة الاحتياطية. احفظ هذا الرمز الجديد خارج الهاتف؛ لن نتمكن من عرضه مرة أخرى.'),
                const SizedBox(height: 12),
                SelectableText(
                  newRecoveryCode,
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                OutlinedButton.icon(
                  onPressed: () => Clipboard.setData(ClipboardData(text: newRecoveryCode)),
                  icon: const Icon(Icons.copy),
                  label: const Text('نسخ الرمز'),
                ),
              ],
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('احتفظت بالرمز'),
              ),
            ],
          ),
        );
      }
      code.dispose(); pass.dispose(); confirm.dispose();
    } catch (e) { if (mounted) setState(() => _error = 'تعذرت استعادة النسخة الاحتياطية: $e'); }
  }

  Future<void> _externalLogout() async {
    await _licenseSecureStorage.delete(key: _activeSessionUsernameKey);
    final prefs = await SharedPreferences.getInstance();
    final rememberLogin = prefs.getBool(_rememberLoginKey) ?? false;
    if (!rememberLogin) {
      await prefs.remove(_savedLoginUsernameKey);
      await _licenseSecureStorage.delete(key: _savedLoginPasswordKey);
    }
    if (!mounted) return;
    setState(() {
      _unlocked = false;
      if (!rememberLogin) {
        _user.clear();
        _pass.clear();
      }
      _rememberLogin = rememberLogin;
      _error = '';
    });
    authenticatedUsername.value = '';
  }

  @override
  void dispose() {
    authLogoutSignal.removeListener(_externalLogout);
    _user.dispose();
    _pass.dispose();
    _licenseInput.dispose();
    super.dispose();
  }

  InputDecoration _dec(String label) =>
      InputDecoration(labelText: label, border: const OutlineInputBorder());

  @override
  Widget build(BuildContext context) {
    if (_loading)
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (_unlocked) return widget.child;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: Center(
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.account_balance, size: 52),
                        const SizedBox(height: 12),
                        Text(
                          'تسجيل الدخول',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 8),
                        Text('أدخل بيانات حسابك للمتابعة.'),
                        const SizedBox(height: 20),
                        TextField(
                          controller: _user,
                          decoration: _dec('اسم المستخدم'),
                          textInputAction: TextInputAction.next,
                          onChanged: (value) async {
                            final prefs = await SharedPreferences.getInstance();
                            await prefs.setString(
                              _savedLoginUsernameKey,
                              value.trim().toLowerCase(),
                            );
                          },
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _pass,
                          obscureText: !_showLoginPass,
                          decoration: _dec('كلمة المرور').copyWith(
                            suffixIcon: IconButton(
                              tooltip: _showLoginPass
                                  ? 'إخفاء كلمة المرور'
                                  : 'إظهار كلمة المرور',
                              onPressed: () => setState(
                                () => _showLoginPass = !_showLoginPass,
                              ),
                              icon: Icon(
                                _showLoginPass
                                    ? Icons.visibility_off
                                    : Icons.visibility,
                              ),
                            ),
                          ),
                          onSubmitted: (_) => _login(),
                        ),
                        if (!permanentLicenseActive.value) ...[
                          const Divider(height: 28),
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  'معرّف الجهاز للتنشيط',
                                  style: TextStyle(fontWeight: FontWeight.w600),
                                ),
                              ),
                              IconButton(
                                tooltip: 'نسخ معرّف الجهاز',
                                onPressed: _deviceId.isEmpty
                                    ? null
                                    : _copyDeviceId,
                                icon: const Icon(Icons.copy),
                              ),
                            ],
                          ),
                          SelectableText(
                            _deviceId.isEmpty
                                ? 'جارٍ قراءة معرّف الجهاز...'
                                : _deviceId,
                            textDirection: TextDirection.ltr,
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _licenseInput,
                            minLines: 2,
                            maxLines: 4,
                            textDirection: TextDirection.ltr,
                            decoration: _dec('رمز التنشيط الدائم'),
                          ),
                          const SizedBox(height: 8),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              onPressed: _activating ? null : _activateLicense,
                              icon: _activating
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.verified_user),
                              label: const Text('تنشيط النسخة الدائمة'),
                            ),
                          ),
                          if (_licenseMessage.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                _licenseMessage,
                                style: TextStyle(
                                  color: permanentLicenseActive.value
                                      ? Colors.green
                                      : Colors.orange,
                                ),
                              ),
                            ),
                        ],
                        if (permanentLicenseActive.value)
                          const Text(
                            'النسخة الدائمة مفعّلة على هذا الجهاز',
                            style: TextStyle(
                              color: Colors.green,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _rememberLogin,
                          onChanged: (value) async {
                            final enabled = value == true;
                            final prefs = await SharedPreferences.getInstance();
                            await prefs.setBool(_rememberLoginKey, enabled);
                            if (!enabled) {
                              await _licenseSecureStorage.delete(
                                key: _savedLoginPasswordKey,
                              );
                            }
                            if (!mounted) return;
                            setState(() {
                              _rememberLogin = enabled;
                              if (!enabled) _pass.clear();
                              _error = enabled
                                  ? 'سيتم حفظ كلمة المرور بشكل آمن بعد تسجيل الدخول التالي.'
                                  : 'تم إيقاف تذكر كلمة المرور.';
                            });
                          },
                          title: const Text('تذكر بيانات تسجيل الدخول'),
                          subtitle: const Text(
                            'يحفظ كلمة المرور بشكل آمن ويملؤها تلقائياً عند تسجيل الدخول بعد تسجيل الخروج.',
                          ),
                          controlAffinity: ListTileControlAffinity.leading,
                        ),
                        if (_error.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Text(
                              _error,
                              style: const TextStyle(color: Colors.red),
                            ),
                          ),
                        const SizedBox(height: 18),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: _login,
                            child: const Text('دخول'),
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextButton(onPressed: _recoverLocalManagerPassword, child: const Text('نسيت كلمة المرور؟ استرداد الحساب')),
                        TextButton(onPressed: _restoreAccountBackupBeforeLogin, child: const Text('استعادة حساب من نسخة احتياطية')),
                        TextButton(
                          onPressed: _openCreateAccountFlow,
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            visualDensity: VisualDensity.compact,
                          ),
                          child: const Text(
                            'إنشاء حساب',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                        if (!permanentLicenseActive.value) ...[
                          const SizedBox(height: 8),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              onPressed: () => _login(freeTrial: true),
                              icon: const Icon(Icons.play_circle_outline),
                              label: const Text('تجربة مجانية دون تنشيط'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class UserManagementDialog extends StatefulWidget {
  const UserManagementDialog({
    super.key,
    required this.onLinkNewDevice,
    required this.onDeleteEmployee,
  });
  final Future<void> Function(String username) onLinkNewDevice;
  final Future<void> Function(Map<String, dynamic> employee) onDeleteEmployee;
  @override
  State<UserManagementDialog> createState() => _UserManagementDialogState();
}

class _UserManagementDialogState extends State<UserManagementDialog> {
  List<Map<String, dynamic>> _users = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final rows = (prefs.getStringList(_accountsStorageKey) ?? [])
        .map((e) {
          try {
            return Map<String, dynamic>.from(jsonDecode(e));
          } catch (_) {
            return <String, dynamic>{};
          }
        })
        .where((e) => e.isNotEmpty)
        .toList();

    // لا تعرض إلا الموظفين المرتبطين بالمدير ومساحة العمل الحاليين.
    // الحسابات القديمة أو التي لم تُعتمد بعد تبقى محفوظة، لكنها لا تظهر
    // في قائمة موظفي أي مدير قبل اكتمال الربط.
    final managerUsername = authenticatedUsername.value.trim().toLowerCase();
    final manager = rows.firstWhere(
      (account) =>
          account['role']?.toString() == 'manager' &&
          account['username']?.toString().trim().toLowerCase() ==
              managerUsername,
      orElse: () => <String, dynamic>{},
    );
    final workspaceId = manager['workspaceId']?.toString().trim() ?? '';
    final employees = workspaceId.isEmpty
        ? <Map<String, dynamic>>[]
        : rows.where((account) {
            return account['role']?.toString() == 'employee' &&
                account['managerUsername']
                        ?.toString()
                        .trim()
                        .toLowerCase() ==
                    managerUsername &&
                account['workspaceId']?.toString().trim() == workspaceId;
          }).toList();

    if (mounted) {
      setState(() {
        _users = employees;
        _loading = false;
      });
    }
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    // ادمج تعديلات الموظفين الظاهرين مع القائمة الكاملة حتى لا يؤدي
    // حفظ صلاحيات موظف إلى حذف حسابات المديرين أو موظفي مساحات أخرى.
    final allAccounts = (prefs.getStringList(_accountsStorageKey) ?? [])
        .map((raw) {
          try {
            return Map<String, dynamic>.from(jsonDecode(raw));
          } catch (_) {
            return <String, dynamic>{};
          }
        })
        .where((account) => account.isNotEmpty)
        .toList();

    for (final user in _users) {
      final accountId = user['accountId']?.toString() ?? '';
      final username = user['username']?.toString().trim().toLowerCase() ?? '';
      final managerUsername =
          user['managerUsername']?.toString().trim().toLowerCase() ?? '';
      final workspaceId = user['workspaceId']?.toString().trim() ?? '';
      final index = allAccounts.indexWhere((account) {
        if (accountId.isNotEmpty &&
            account['accountId']?.toString() == accountId) {
          return true;
        }
        return account['username']?.toString().trim().toLowerCase() ==
                username &&
            account['managerUsername']
                    ?.toString()
                    .trim()
                    .toLowerCase() ==
                managerUsername &&
            account['workspaceId']?.toString().trim() == workspaceId;
      });
      if (index >= 0) {
        allAccounts[index] = Map<String, dynamic>.from(user);
      } else {
        allAccounts.add(Map<String, dynamic>.from(user));
      }
    }

    await prefs.setStringList(
      _accountsStorageKey,
      allAccounts.map(jsonEncode).toList(),
    );
  }

  Future<void> _editPermissions(int index) async {
    if (authenticatedRole.value != 'manager' ||
        _users[index]['role'] == 'manager')
      return;
    final current = (_users[index]['permissions'] is List)
        ? (_users[index]['permissions'] as List)
              .map((e) => int.tryParse(e.toString()))
              .whereType<int>()
              .toSet()
        : {..._defaultEmployeePages};
    final selected = <int>{...current};
    final result = await showDialog<Set<int>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: Text('صلاحيات ${_users[index]['username']}'),
          content: SizedBox(
            width: 360,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: _pagePermissionLabels.entries
                    .map(
                      (entry) => CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(entry.value),
                        value: selected.contains(entry.key),
                        onChanged: (value) => refresh(() {
                          if (value == true) {
                            selected.add(entry.key);
                          } else {
                            selected.remove(entry.key);
                          }
                        }),
                      ),
                    )
                    .toList(),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, selected),
              child: const Text('حفظ الصلاحيات'),
            ),
          ],
        ),
      ),
    );
    if (result != null) {
      _users[index]['permissions'] = result.toList()..sort();
      await _save();
      if (mounted) setState(() {});
    }
  }

  Future<void> _toggleActive(int index) async {
    if (authenticatedRole.value != 'manager' ||
        _users[index]['role'] == 'manager')
      return;
    setState(() => _users[index]['active'] = _users[index]['active'] == false);
    await _save();
  }

  Future<void> _deleteEmployee(int index) async {
    if (authenticatedRole.value != 'manager' ||
        index < 0 ||
        index >= _users.length ||
        _users[index]['role'] == 'manager') {
      return;
    }
    final employee = Map<String, dynamic>.from(_users[index]);
    final username = employee['username']?.toString() ?? '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('حذف حساب الموظف'),
        content: Text(
          'هل تريد حذف الموظف "$username" من قائمة موظفي هذا النشاط؟ '
          'سيتم إلغاء ربط جهازه ومنعه من المزامنة مع هذا المدير، '
          'ولا يمكن التراجع عن ذلك.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('حذف الموظف'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await widget.onDeleteEmployee(employee);
    if (!mounted) return;
    setState(() => _users.removeAt(index));
  }

  @override
  void dispose() {
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (authenticatedRole.value != 'manager')
      return const AlertDialog(content: Text('هذه الصلاحية متاحة للمدير فقط.'));
    return AlertDialog(
      title: const Text('إدارة الموظفين المعتمدين'),
      content: SizedBox(
        width: MediaQuery.sizeOf(context).width * 0.78,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ..._users.asMap().entries.map((entry) {
                      final i = entry.key;
                      final u = entry.value;
                      return Card(
                        margin: const EdgeInsets.symmetric(vertical: 6),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ListTile(
                              dense: true,
                              leading: Icon(
                                u['role'] == 'manager'
                                    ? Icons.admin_panel_settings
                                    : Icons.person,
                              ),
                              title: Text(
                                u['username']?.toString() ?? '',
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                                textDirection: TextDirection.ltr,
                              ),
                              subtitle: Text(
                                '${u['role'] == 'manager' ? 'مدير' : 'موظف'} • ${u['active'] == false ? 'معطّل' : 'نشط'}',
                              ),
                            ),
                            if (u['role'] != 'manager')
                              Padding(
                                padding: const EdgeInsetsDirectional.fromSTEB(
                                  8,
                                  0,
                                  8,
                                  8,
                                ),
                                child: Wrap(
                                  alignment: WrapAlignment.center,
                                  spacing: 4,
                                  runSpacing: 4,
                                  children: [
                                    TextButton.icon(
                                      icon: const Icon(Icons.tune, size: 18),
                                      label: const Text('الصلاحيات'),
                                      onPressed: () => _editPermissions(i),
                                    ),
                                    TextButton.icon(
                                      icon: const Icon(
                                        Icons.bluetooth_searching,
                                        size: 18,
                                      ),
                                      label: const Text('تغيير الجهاز'),
                                      onPressed: u['active'] == false
                                          ? null
                                          : () => widget.onLinkNewDevice(
                                              u['username'].toString(),
                                            ),
                                    ),
                                    TextButton.icon(
                                      icon: Icon(
                                        u['active'] == false
                                            ? Icons.person
                                            : Icons.person_off,
                                        size: 18,
                                      ),
                                      label: Text(
                                        u['active'] == false
                                            ? 'تفعيل الحساب'
                                            : 'تعطيل الحساب',
                                      ),
                                      onPressed: () => _toggleActive(i),
                                    ),
                                    TextButton.icon(
                                      style: TextButton.styleFrom(
                                        foregroundColor: Colors.red,
                                      ),
                                      icon: const Icon(
                                        Icons.delete_outline,
                                        size: 18,
                                      ),
                                      label: const Text('حذف'),
                                      onPressed: () => _deleteEmployee(i),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      );
                    }),
                    const Divider(),
                    const Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        'تتم إضافة الموظفين عند حضورهم بأجهزتهم والاتصال عبر البلوتوث، ثم موافقة المدير على طلب الانضمام.',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('إغلاق'),
        ),
      ],
    );
  }
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BusinessAccountingApp());
}

class BusinessAccountingApp extends StatelessWidget {
  const BusinessAccountingApp({super.key});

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
        final bodySize = (display['bodyFontSize'] as num?)?.toDouble() ?? 14.0;
        final brightness = darkMode ? Brightness.dark : Brightness.light;
        final colorScheme = ColorScheme.fromSeed(
          seedColor: const Color(0xFFB89550),
          brightness: brightness,
          surface: background,
        );
        final baseTextTheme =
            ThemeData(
              brightness: brightness,
              useMaterial3: true,
            ).textTheme.apply(
              bodyColor: bodyColor,
              displayColor: headingColor,
              fontSizeFactor: 1,
            );

        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'النظام المحاسبي',
          // احجز مساحة آمنة لكل صفحات التطبيق حتى لا تتداخل القوائم
          // والأزرار مع شريط حالة Android أو أزرار التنقل السفلية.
          builder: (context, child) => Directionality(
            textDirection: TextDirection.rtl,
            child: SafeArea(child: child ?? const SizedBox.shrink()),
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
          home: const AuthGate(child: HomePage()),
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
  String inventorySearchQuery = '';
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  bool loading = true;
  OverlayEntry? _messageOverlay;
  Timer? _messageTimer;
  final BluetoothSyncService _bluetoothSync = BluetoothSyncService();
  StreamSubscription<BluetoothSyncEvent>? _bluetoothEventsSubscription;
  final Set<String> _approvalDialogsOpen = {};
  final Set<String> _syncSendInProgress = {};
  final Map<String, Future<void>> _syncMessageChains = {};
  Timer? _syncRetryTimer;
  final Map<String, String> _authorizedSyncConnections = {};
  // Tracks the claimed device ID from hello even before authorization completes.
  final Map<String, String> _syncConnectionDeviceIds = {};
  final Map<String, String> _pendingPairingCodes = {};
  final Map<String, Completer<bool>> _pairingResponses = {};
  // Employee-side proof that this connection completed a user-entered challenge.
  final Set<String> _employeeVerificationPending = {};
  final Map<String, Map<String, List<Map<String, dynamic>>>>
  _incomingSnapshots = {};
  final Map<String, String> _incomingSnapshotDigests = {};
  final Map<String, List<String>> _incomingSnapshotCoveredOperations = {};

  final Map<String, List<Map<String, dynamic>>> data = {
    'purchases': [],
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
    'auditLog': [],
    // طابور مستقل للعمليات التي ستُرسل لاحقاً إلى جهاز المدير.
    'syncOutbox': [],
    'syncProcessed': [],
    'syncConflicts': [],
  };

  // إعدادات مستقلة عن سجلات المحاسبة للحفاظ على توافق البيانات القديمة.
  Map<String, dynamic> settings = {
    'currencySymbol': '',
    'displaySettings': defaultDisplaySettings(),
    'storeName': 'اسم النشاط التجاري',
    'storePhone': '',
    'storeAddress': '',
    'storeCommercialRegister': '',
    'storeTaxNumber': '',
    'storeOtherDetails': '',
    'invoiceFontSizes': {
      'storeTitle': 15.0,
      'header': 8.5,
      'details': 8.5,
      'table': 7.5,
      'totals': 8.5,
      'footer': 10.0,
    },
    'reportPrintHeader': {
      'content': '{اسم النشاط التجاري}\nالعنوان: {العنوان}\nالهاتف: {الهاتف}',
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
    'invoicePrintEnding': {
      'content': 'شكراً لثقتكم بـ{اسم النشاط التجاري}',
      'fontSize': 12.0,
      'lineSpacing': 2.0,
      'alignment': 'وسط',
      'color': '#222222',
    },
    'decimalDigits': 2,
    'defaultPurchasePayment': 'نقدي',
    'defaultSalePayment': 'نقدي',
    'defaultUnit': 'قطعة',
    'weekStartDay': 'الاثنين',
    'units': ['قطعة', 'كغ', 'غرام', 'ليتر', 'مل', 'علبة', 'كرتونة'],
    'types': ['عام'],
  };

  // ترتيب القائمة الجانبية؛ النسخ الاحتياطي متاح من داخل الإعدادات فقط.
  final List<int> drawerPageOrder = [
    0,
    1,
    2,
    6,
    7,
    8,
    9,
    10,
    11,
    12,
    13,
    14,
    17,
    16,
  ];

  // أرقام الصفحات القديمة محجوزة للتوافق الداخلي فقط، ولا توجد لها شاشات.
  static const Set<int> retiredLegacyPages = {3, 4, 5};

  final List<String> pageNames = [
    'الرئيسية',
    'المشتريات',
    'المخزون',
    'غير مستخدم',
    'غير مستخدم',
    'غير مستخدم',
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
      final values = saved
          .map((e) => e.toString())
          .where((e) => e.trim().isNotEmpty)
          .toSet()
          .toList();
      if (values.isNotEmpty) {
        if (!values.contains('سم²')) values.add('سم²');
        return values;
      }
    }
    return ['قطعة', 'كغ', 'غرام', 'ليتر', 'مل', 'علبة', 'كرتونة'];
  }

  String get defaultUnit => units.contains(settings['defaultUnit']?.toString())
      ? settings['defaultUnit'].toString()
      : units.first;

  List<String> get types {
    const core = ['عام'];
    final saved = settings['types'];
    final extras = saved is List
        ? saved
              .map((e) => normalizeType(e))
              .where((e) => e.trim().isNotEmpty)
              .toList()
        : <String>[];
    return {...core, ...extras}.toList();
  }

  Map<String, dynamic> defaultSettings() => {
    'currencySymbol': '',
    'displaySettings': defaultDisplaySettings(),
    'reportPrintHeader': {
      'content': '{اسم النشاط التجاري}\nالعنوان: {العنوان}\nالهاتف: {الهاتف}',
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
    'invoicePrintEnding': {
      'content': 'شكراً لثقتكم بـ{اسم النشاط التجاري}',
      'fontSize': 12.0,
      'lineSpacing': 2.0,
      'alignment': 'وسط',
      'color': '#222222',
    },
    'decimalDigits': 2,
    'defaultPurchasePayment': 'نقدي',
    'defaultSalePayment': 'نقدي',
    'defaultUnit': 'قطعة',
    'weekStartDay': 'الاثنين',
    'units': ['قطعة', 'كغ', 'غرام', 'ليتر', 'مل', 'علبة', 'كرتونة'],
    'types': ['عام'],
  };

  @override
  void initState() {
    super.initState();
    _bluetoothEventsSubscription = _bluetoothSync.events.listen(
      _handleBluetoothSyncEvent,
    );
    if (authenticatedRole.value != 'manager') {
      _bluetoothSync.resumeAutoReconnect(
        storageKey: _syncPreferenceKey('manager_address'),
      );
    } else {
      _restoreManagerBluetoothServer();
    }
    _syncRetryTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      for (final connectionId in _authorizedSyncConnections.keys.toList()) {
        _sendPendingSyncOperations(connectionId);
      }
    });
    loadData();
  }

  @override
  void dispose() {
    _messageTimer?.cancel();
    _syncRetryTimer?.cancel();
    _messageOverlay?.remove();
    _messageOverlay = null;
    _bluetoothEventsSubscription?.cancel();
    _bluetoothSync.dispose();
    super.dispose();
  }

  Future<void> _prepareEmployeeDeviceReplacement(String username) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _syncPreferenceKey('pending_device_replacement_username'),
      username.trim().toLowerCase(),
    );
    await prefs.setInt(
      _syncPreferenceKey('pending_device_replacement_expires_at'),
      DateTime.now().add(const Duration(minutes: 5)).millisecondsSinceEpoch,
    );
    try {
      await _bluetoothSync.startListening();
      await _bluetoothSync.makeDiscoverable();
      await prefs.setBool(_syncPreferenceKey('manager_server_enabled'), true);
      msg(
        'جهاز المدير جاهز. اطلب من الموظف الاتصال عبر البلوتوث وإدخال رمز التحقق.',
      );
    } catch (error) {
      await prefs.remove(
        _syncPreferenceKey('pending_device_replacement_username'),
      );
      await prefs.remove(
        _syncPreferenceKey('pending_device_replacement_expires_at'),
      );
      msg('تعذر تجهيز ربط الجهاز الجديد: $error');
    }
  }

  Future<void> _restoreManagerBluetoothServer() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted ||
        prefs.getBool(_syncPreferenceKey('manager_server_enabled')) != true)
      return;
    try {
      await _bluetoothSync.startListening();
      await _bluetoothSync.makeDiscoverable();
    } catch (error) {
      msg('تعذر استعادة استقبال البلوتوث بعد تسجيل الدخول: $error');
    }
  }

  String today() => DateTime.now().toIso8601String().substring(0, 10);

  double n(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString().replaceAll(',', '.') ?? '') ?? 0;
  }

  String money(double value) {
    final configuredDigits =
        int.tryParse(settings['decimalDigits']?.toString() ?? '') ?? 2;
    final digits = configuredDigits.clamp(0, 4).toInt();
    final currency = settings['currencySymbol']?.toString().trim();
    return currency == null || currency.isEmpty
        ? value.toStringAsFixed(digits)
        : '${value.toStringAsFixed(digits)} $currency';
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
    return parseDate(
      row['date'] ?? row['createdAt'] ?? row['created_at'] ?? row['timestamp'],
    );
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
      onTap: options.isEmpty
          ? null
          : () async {
              final controller = TextEditingController();
              final result = await showDialog<String>(
                context: context,
                builder: (dialogContext) => StatefulBuilder(
                  builder: (dialogContext, refresh) {
                    final query = controller.text.trim().toLowerCase();
                    final filtered = options.where((option) {
                      final label = (labels?[option] ?? option).toLowerCase();
                      return label.contains(query) ||
                          option.toLowerCase().contains(query);
                    }).toList();
                    return AlertDialog(
                      title: const Text('ابحث واختر'),
                      content: SizedBox(
                        width: 420,
                        height: 420,
                        child: Column(
                          children: [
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
                                  ? const Center(
                                      child: Text('لا توجد نتائج مطابقة'),
                                    )
                                  : ListView.builder(
                                      itemCount: filtered.length,
                                      itemBuilder: (_, index) {
                                        final option = filtered[index];
                                        return ListTile(
                                          title: Text(
                                            labels?[option] ?? option,
                                          ),
                                          trailing: option == selected
                                              ? const Icon(
                                                  Icons.check,
                                                  color: Colors.green,
                                                )
                                              : null,
                                          onTap: () => Navigator.pop(
                                            dialogContext,
                                            option,
                                          ),
                                        );
                                      },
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
                      ],
                    );
                  },
                ),
              );
              controller.dispose();
              if (result != null) onChanged(result);
            },
      child: InputDecorator(
        decoration:
            (decoration ?? const InputDecoration(border: OutlineInputBorder()))
                .copyWith(suffixIcon: const Icon(Icons.arrow_drop_down)),
        child: Text(
          selected == null ? (hint ?? 'اختر') : (labels?[selected] ?? selected),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: selected == null ? Colors.grey.shade600 : null,
          ),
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
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('من تاريخ'),
                subtitle: Text(
                  start == null
                      ? 'غير محدد'
                      : start!.toIso8601String().substring(0, 10),
                ),
                trailing: const Icon(Icons.calendar_month),
                onTap: () async {
                  final picked = await showDatePicker(
                    context: dialogContext,
                    initialDate: start ?? DateTime.now(),
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100),
                  );
                  if (picked != null)
                    refresh(() {
                      start = dateOnly(picked);
                      if (end != null && end!.isBefore(start!)) end = start;
                    });
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('إلى تاريخ'),
                subtitle: Text(
                  end == null
                      ? 'غير محدد'
                      : end!.toIso8601String().substring(0, 10),
                ),
                trailing: const Icon(Icons.calendar_month),
                onTap: () async {
                  final picked = await showDatePicker(
                    context: dialogContext,
                    initialDate: end ?? start ?? DateTime.now(),
                    firstDate: start ?? DateTime(2000),
                    lastDate: DateTime(2100),
                  );
                  if (picked != null) refresh(() => end = dateOnly(picked));
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                setState(() {
                  _listRangeStarts.remove(key);
                  _listRangeEnds.remove(key);
                });
                Navigator.pop(dialogContext);
              },
              child: const Text('إلغاء التصفية'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إغلاق'),
            ),
            FilledButton(
              onPressed: () {
                if (start != null && end != null && end!.isBefore(start!)) {
                  msg('تاريخ النهاية يجب أن يكون بعد تاريخ البداية');
                  return;
                }
                setState(() {
                  _listRangeStarts[key] = start;
                  _listRangeEnds[key] = end;
                });
                Navigator.pop(dialogContext);
              },
              child: const Text('تطبيق'),
            ),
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
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => _editListDateRange(key),
              icon: const Icon(Icons.date_range),
              label: Text('الفترة: $label', overflow: TextOverflow.ellipsis),
            ),
          ),
          if (active)
            IconButton(
              tooltip: 'إلغاء التصفية',
              onPressed: () => setState(() {
                _listRangeStarts.remove(key);
                _listRangeEnds.remove(key);
              }),
              icon: const Icon(Icons.clear),
            ),
        ],
      ),
    );
  }

  int get weekStartWeekday {
    switch (settings['weekStartDay']?.toString()) {
      case 'السبت':
        return DateTime.saturday;
      case 'الأحد':
        return DateTime.sunday;
      default:
        return DateTime.monday;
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
    final legacyAlreadyMigrated =
        prefs.getBool(_legacyAccountDataMigratedKey) == true;
    final scopedSettingsKey = _accountScopedStorageKey('app_settings');
    if (!legacyAlreadyMigrated &&
        authenticatedRole.value == 'manager' &&
        prefs.getString(scopedSettingsKey) == null) {
      // ترحيل بيانات النسخة القديمة مرة واحدة فقط إلى أول حساب يستخدم هذا الجهاز.
      final legacySettings = prefs.getString('app_settings');
      if (legacySettings != null)
        await prefs.setString(scopedSettingsKey, legacySettings);
      for (final key in data.keys) {
        final legacyValue = prefs.getString(key);
        if (legacyValue != null &&
            prefs.getString(_accountScopedStorageKey(key)) == null) {
          await prefs.setString(_accountScopedStorageKey(key), legacyValue);
        }
      }
      await prefs.setBool(_legacyAccountDataMigratedKey, true);
    }

    final rawSettings = prefs.getString(scopedSettingsKey);
    if (rawSettings != null) {
      try {
        final decodedSettings = jsonDecode(rawSettings);
        if (decodedSettings is Map) {
          settings = {
            ...settings,
            ...Map<String, dynamic>.from(decodedSettings),
          };
        }
      } catch (_) {}
    }

    for (final key in data.keys) {
      final raw = prefs.getString(_accountScopedStorageKey(key));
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

    // Recover an interrupted first-pair snapshot before normal startup mutations.
    final pendingSnapshotRollback = prefs.getString(
      _syncPreferenceKey('snapshot_rollback'),
    );
    if (pendingSnapshotRollback != null) {
      if (prefs.getBool(_syncPreferenceKey('initial_snapshot_complete')) ==
          true) {
        // The snapshot was committed; only cleanup was interrupted.
        await prefs.remove(_syncPreferenceKey('snapshot_rollback'));
      } else {
        var recovered = false;
        try {
          final rollback = Map<String, dynamic>.from(
            jsonDecode(pendingSnapshotRollback) as Map,
          );
          for (final section in [..._syncableSections, 'syncOutbox']) {
            final rows = rollback[section];
            if (rows is! List)
              throw StateError('Invalid snapshot rollback section: $section');
            data[section] = rows
                .whereType<Map>()
                .map((row) => Map<String, dynamic>.from(row))
                .toList();
            await prefs.setString(
              _accountScopedStorageKey(section),
              jsonEncode(data[section]),
            );
          }
          recovered = true;
        } catch (_) {
          // Keep the rollback marker if recovery itself fails; never mark bootstrap complete.
        }
        if (recovered)
          await prefs.remove(_syncPreferenceKey('snapshot_rollback'));
      }
    }

    // مساحة العمل تبدأ بلا أصناف أو معاملات أو سجلات نشاط قديمة.

    // إعادة ترقيم جميع فواتير المبيعات والمشتريات مرة واحدة عند تحميل البيانات،
    // مع تحديث رقم الفاتورة في سجلات الديون المرتبطة دون تغيير المبالغ أو الحركات.
    await renumberAllInvoices();
    await saveCapitalSnapshot();
    await prefs.setString(
      _accountScopedStorageKey('sales'),
      jsonEncode(data['sales']),
    );
    await prefs.setString(
      _accountScopedStorageKey('purchases'),
      jsonEncode(data['purchases']),
    );
    await prefs.setString(
      _accountScopedStorageKey('debts'),
      jsonEncode(data['debts']),
    );
    await prefs.setString(
      _accountScopedStorageKey('capitalSnapshots'),
      jsonEncode(data['capitalSnapshots']),
    );
    await prefs.setString(
      _accountScopedStorageKey('items'),
      jsonEncode(data['items']),
    );
    await prefs.setString(
      _accountScopedStorageKey('app_settings'),
      jsonEncode(settings),
    );
    await _persistLocalTrialUsage();
    appDisplayNotifier.value = Map<String, dynamic>.from(
      defaultDisplaySettings()..addAll(
        settings['displaySettings'] is Map
            ? Map<String, dynamic>.from(settings['displaySettings'])
            : <String, dynamic>{},
      ),
    );
    if (mounted) setState(() => loading = false);
  }

  Future<void> _persistLocalTrialUsage() async {
    if (!trialRecordValid.value || _trialDeviceId.isEmpty) return;
    try {
      final stored = await _licenseSecureStorage.read(
        key: _trialSecureRecordKey,
      );
      if (stored == null || stored.isEmpty) {
        trialRecordValid.value = false;
        return;
      }
      final record = Map<String, dynamic>.from(jsonDecode(stored) as Map);
      if (record['version'] != 1 ||
          record['device_id']?.toString() != _trialDeviceId ||
          DateTime.tryParse(record['started_at']?.toString() ?? '') == null) {
        trialRecordValid.value = false;
        return;
      }

      final itemCount = data['items'] is List
          ? (data['items'] as List).length
          : 0;
      final invoiceIds = <String>{};
      final sales = data['sales'] is List ? data['sales'] as List : const [];
      for (final row in sales) {
        if (row is! Map ||
            row['isCancelled'] == true ||
            row['status']?.toString() == 'cancelled' ||
            row['status']?.toString() == 'ملغاة') {
          continue;
        }
        final id =
            (row['invoiceId'] ?? row['invoiceNumber'] ?? row['createdAt'] ?? '')
                .toString();
        if (id.isNotEmpty) invoiceIds.add(id);
      }

      final previousItems = int.tryParse(
        record['item_count']?.toString() ?? '0',
      ) ?? 0;
      final previousSales = int.tryParse(
        record['sale_count']?.toString() ?? '0',
      ) ?? 0;
      record['item_count'] = math.max(previousItems, itemCount);
      record['sale_count'] = math.max(previousSales, invoiceIds.length);
      final updated = jsonEncode(record);
      await _licenseSecureStorage.write(
        key: _trialSecureRecordKey,
        value: updated,
      );
      if (await _licenseSecureStorage.read(key: _trialSecureRecordKey) !=
          updated) {
        trialRecordValid.value = false;
      }
    } catch (error, stackTrace) {
      debugPrint('Persisting local trial usage failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      trialRecordValid.value = false;
    }
  }

  Future<void> saveData() async {
    await saveCapitalSnapshot();
    final prefs = await SharedPreferences.getInstance();
    for (final key in data.keys) {
      await prefs.setString(
        _accountScopedStorageKey(key),
        jsonEncode(data[key]),
      );
    }
    await prefs.setString(
      _accountScopedStorageKey('app_settings'),
      jsonEncode(settings),
    );
    await _persistLocalTrialUsage();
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
                      border: Border.all(
                        color: const Color(0xFFFFD166),
                        width: 2,
                      ),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black45,
                          blurRadius: 22,
                          offset: Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 18,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.notifications_active,
                            color: Color(0xFFFFD166),
                            size: 28,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              text,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () {
                              _messageTimer?.cancel();
                              dismissEntry();
                            },
                            icon: const Icon(
                              Icons.close,
                              color: Colors.white,
                              size: 20,
                            ),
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

  String _auditActor() => authenticatedUsername.value.isEmpty
      ? 'غير معروف'
      : authenticatedUsername.value;

  void _appendAudit(
    String action,
    String section, {
    String? recordId,
    String? deviceId,
    Map<String, dynamic>? details,
  }) {
    final log = data['auditLog'];
    if (log == null) return;
    log.add(<String, dynamic>{
      'id': 'AUD-${DateTime.now().microsecondsSinceEpoch}',
      'action': action,
      'section': section,
      'recordId': recordId,
      'user': _auditActor(),
      'userRole': authenticatedRole.value,
      if (deviceId != null && deviceId.isNotEmpty) 'deviceId': deviceId,
      'deviceTimestamp': DateTime.now().toIso8601String(),
      if (details != null) 'details': details,
    });
    if (log.length > 5000) {
      log.removeRange(0, log.length - 5000);
    }
  }

  static const Set<String> _syncableSections = {
    'purchases',
    'sales',
    'expenses',
    'debts',
    'debtPayments',
    'cashMovements',
    'capitalSnapshots',
    'customers',
    'suppliers',
    'items',
    'stockIssues',
    'stockAdjustments',
  };

  String _syncRecordIdentity(Map<String, dynamic> row) {
    for (final key in [
      'id',
      'invoiceId',
      'expenseId',
      'issueId',
      'adjustmentId',
      'paymentId',
    ]) {
      final value = row[key]?.toString().trim() ?? '';
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  String _syncPreferenceKey(String key) =>
      _accountScopedStorageKey('sync_$key');

  String _syncPairingTokenKey() =>
      'bluetooth_manager_pairing_token_${Uri.encodeComponent(authenticatedUsername.value.trim().toLowerCase())}';

  Future<Map<String, dynamic>> _currentLoginAccount() async {
    final prefs = await SharedPreferences.getInstance();
    final accounts = (prefs.getStringList(_accountsStorageKey) ?? <String>[])
        .map((raw) {
          try {
            return Map<String, dynamic>.from(jsonDecode(raw) as Map);
          } catch (_) {
            return <String, dynamic>{};
          }
        })
        .where((account) => account.isNotEmpty)
        .toList();
    return accounts.firstWhere(
      (account) =>
          account['username']?.toString().toLowerCase() ==
          authenticatedUsername.value.trim().toLowerCase(),
      orElse: () => <String, dynamic>{},
    );
  }

  Future<void> _handleBluetoothSyncEvent(BluetoothSyncEvent event) async {
    if (!mounted) return;
    if (event.type == 'connected' && event.connectionId != null) {
      try {
        final deviceId = await _syncDeviceId();
        const secureStorage = FlutterSecureStorage();
        final account = await _currentLoginAccount();
        final pairingToken = await secureStorage.read(
          key: _syncPairingTokenKey(),
        );
        final prefs = await SharedPreferences.getInstance();
        final workspaceId = account['workspaceId']?.toString() ?? '';
        final challenge = List<int>.generate(
          24,
          (_) => math.Random.secure().nextInt(256),
        ).map((value) => value.toRadixString(16).padLeft(2, '0')).join();
        String? identityProof;
        if (pairingToken != null && workspaceId.isNotEmpty) {
          try {
            identityProof = DeviceIdentity(
              deviceId: deviceId,
              workspaceId: workspaceId,
              secret: pairingToken,
            ).proofFor(challenge);
          } catch (_) {
            // Keep the legacy token path available for older pairings.
          }
        }
        await _bluetoothSync.send(event.connectionId!, {
          'type': 'hello',
          'protocol': 2,
          'deviceId': deviceId,
          'role': authenticatedRole.value,
          'user': authenticatedUsername.value,
          'accountId': account['accountId']?.toString(),
          'managerUsername': account['managerUsername']?.toString(),
          'workspaceId': workspaceId,
          'snapshotComplete':
              prefs.getBool(_syncPreferenceKey('initial_snapshot_complete')) ==
              true,
          if (identityProof != null) ...{
            'identityChallenge': challenge,
            'identityProof': identityProof,
          },
          // Protocol 1 peers still use the legacy pairing token.
          if (identityProof == null && pairingToken != null)
            'pairingToken': pairingToken,
        });
      } catch (error) {
        msg('تعذر بدء المزامنة: $error');
      }
    } else if (event.type == 'disconnected' && event.connectionId != null) {
      final disconnectedId = event.connectionId!;
      final pendingDeviceId = _syncConnectionDeviceIds.remove(disconnectedId);
      if (pendingDeviceId != null) _approvalDialogsOpen.remove(pendingDeviceId);
      _authorizedSyncConnections.remove(disconnectedId);
      _pendingPairingCodes.remove(disconnectedId);
      final pendingResponse = _pairingResponses.remove(disconnectedId);
      if (pendingResponse != null && !pendingResponse.isCompleted) {
        pendingResponse.complete(false);
      }
      _incomingSnapshots.remove(event.connectionId);
      _incomingSnapshotDigests.remove(event.connectionId);
      _incomingSnapshotCoveredOperations.remove(event.connectionId);
      _syncMessageChains.remove(event.connectionId);
      _employeeVerificationPending.remove(event.connectionId);
    } else if (event.type == 'message' &&
        event.connectionId != null &&
        event.payload != null) {
      final connectionId = event.connectionId!;
      // The manager awaits this response inside the hello handler. Bypass the
      // serialized queue here to avoid blocking the response behind that handler.
      if (event.payload!['type'] == 'verificationResponse' &&
          authenticatedRole.value == 'manager') {
        await _processBluetoothSyncMessage(connectionId, event.payload!);
        return;
      }
      final previous = _syncMessageChains[connectionId] ?? Future<void>.value();
      final next = previous.then((_) async {
        try {
          await _processBluetoothSyncMessage(connectionId, event.payload!);
        } catch (error) {
          msg('تعذر معالجة بيانات المزامنة: $error');
        }
      });
      _syncMessageChains[connectionId] = next;
      await next;
    } else if (event.type == 'error') {
      msg(event.messageText ?? 'حدث خطأ في اتصال البلوتوث');
    }
  }

  Future<void> _authorizeSyncDevice(
    String connectionId,
    String remoteId,
    String peerAddress,
    Map<String, dynamic> hello,
  ) async {
    await _ensureCashPasswordVerifier();
    final prefs = await SharedPreferences.getInstance();
    const secureStorage = FlutterSecureStorage();
    final trustedKey = _syncPreferenceKey('trusted_bluetooth_devices');
    final trusted = prefs.getStringList(trustedKey) ?? <String>[];
    final manager = await _currentLoginAccount();
    final managerUsername = authenticatedUsername.value.trim().toLowerCase();
    final workspace = manager['workspaceId']?.toString().trim() ?? '';
    final username = hello['user']?.toString().trim().toLowerCase() ?? '';
    final accountId = hello['accountId']?.toString().trim() ?? '';
    final linked =
        hello['managerUsername']?.toString().trim().toLowerCase() ?? '';
    final employeeWorkspace = hello['workspaceId']?.toString().trim() ?? '';
    if (hello['role']?.toString() != 'employee' || workspace.isEmpty) {
      await _bluetoothSync.send(connectionId, {
        'type': 'authorization',
        'protocol': 1,
        'approved': false,
        'reason': 'invalidEmployeeAccount',
      });
      return;
    }
    final accounts = (prefs.getStringList(_accountsStorageKey) ?? <String>[])
        .map((raw) {
          try {
            return Map<String, dynamic>.from(jsonDecode(raw) as Map);
          } catch (_) {
            return <String, dynamic>{};
          }
        })
        .where((e) => e.isNotEmpty)
        .toList();
    final index = username.isEmpty
        ? -1
        : accounts.indexWhere(
            (e) => e['username']?.toString().trim().toLowerCase() == username,
          );
    final existing = index >= 0 ? accounts[index] : <String, dynamic>{};
    final replacementKey = _syncPreferenceKey(
      'pending_device_replacement_username',
    );
    final pendingReplacement =
        prefs.getString(replacementKey)?.trim().toLowerCase() ?? '';
    final replacementExpiry =
        prefs.getInt(
          _syncPreferenceKey('pending_device_replacement_expires_at'),
        ) ??
        0;
    final replacementRequestValid =
        replacementExpiry > DateTime.now().millisecondsSinceEpoch;
    final replacingDevice =
        replacementRequestValid &&
        pendingReplacement.isNotEmpty &&
        pendingReplacement == username &&
        existing.isNotEmpty &&
        existing['role']?.toString() == 'employee' &&
        existing['managerUsername']?.toString().trim().toLowerCase() ==
            managerUsername &&
        existing['workspaceId']?.toString().trim() == workspace;
    final enrolling =
        linked.isEmpty &&
        employeeWorkspace.isEmpty &&
        accountId.isNotEmpty &&
        hello['snapshotComplete'] != true &&
        existing.isEmpty;
    if (existing.isNotEmpty &&
        (existing['role']?.toString() != 'employee' ||
            (existing['managerUsername']?.toString().trim().isNotEmpty ==
                    true &&
                existing['managerUsername'].toString().trim().toLowerCase() !=
                    managerUsername) ||
            (existing['accountId']?.toString().isNotEmpty == true &&
                existing['accountId'].toString() != accountId &&
                !replacingDevice))) {
      await _bluetoothSync.send(connectionId, {
        'type': 'authorization',
        'protocol': 1,
        'approved': false,
        'reason': 'employeeAccountAlreadyUsed',
      });
      msg('تم رفض الطلب: الحساب موجود مسبقاً أو مرتبط بشركة أخرى.');
      return;
    }
    if (!enrolling &&
        !replacingDevice &&
        (linked != managerUsername ||
            employeeWorkspace != workspace ||
            existing.isEmpty ||
            existing['active'] == false)) {
      await _bluetoothSync.send(connectionId, {
        'type': 'authorization',
        'protocol': 1,
        'approved': false,
        'reason': 'managerAccountMismatch',
      });
      msg('تم رفض الربط: حساب الموظف غير مرتبط بهذه الشركة أو أنه معطّل.');
      return;
    }
    final tokenKey =
        'bluetooth_trusted_device_${Uri.encodeComponent(managerUsername)}_$remoteId';
    final storedToken = await secureStorage.read(key: tokenKey);

    // Device-first reconnect: an already-approved device may authenticate
    // using its workspace-scoped cryptographic identity without presenting
    // an employee username or local account ID.
    if (trusted.contains(remoteId) &&
        storedToken != null &&
        storedToken.isNotEmpty &&
        hello['deviceId']?.toString() == remoteId &&
        employeeWorkspace == workspace &&
        await _isActiveWorkspaceWorker(remoteId)) {
      final challenge = hello['identityChallenge']?.toString() ?? '';
      final proof = hello['identityProof']?.toString() ?? '';
      var proofValid = false;
      if (challenge.isNotEmpty && proof.isNotEmpty) {
        try {
          proofValid = DeviceIdentity(
            deviceId: remoteId,
            workspaceId: workspace,
            secret: storedToken,
          ).verifyProof(challenge, proof);
        } catch (_) {
          proofValid = false;
        }
      }
      if (proofValid) {
        final permissions = await _workspaceDevicePermissions(remoteId);
        _authorizedSyncConnections[connectionId] = remoteId;
        await _bluetoothSync.send(connectionId, {
          'type': 'authorization',
          'protocol': 2,
          'approved': true,
          'pairingToken': storedToken,
          'forceSnapshot': hello['snapshotComplete'] != true,
          'workspaceId': workspace,
          'managerUsername': authenticatedUsername.value,
          'businessSettings': _businessSettingsForSync(),
          'permissions': permissions,
        });
        if (hello['snapshotComplete'] == true) {
          await _sendPendingSyncOperations(connectionId);
        }
        await _markWorkspaceDeviceSynced(remoteId);
        return;
      }
    }

    if (trusted.contains(remoteId)) {
      final alreadyLinkedToThisManager =
          existing.isNotEmpty &&
          existing['role']?.toString() == 'employee' &&
          existing['active'] != false &&
          existing['accountId']?.toString() == accountId &&
          existing['managerUsername']?.toString().trim().toLowerCase() ==
              managerUsername &&
          existing['workspaceId']?.toString().trim() == workspace &&
          existing['deviceAddress']?.toString() == peerAddress;
      final suppliedToken = hello['pairingToken']?.toString() ?? '';
      final challenge = hello['identityChallenge']?.toString() ?? '';
      final suppliedProof = hello['identityProof']?.toString() ?? '';
      var identityProofValid = false;
      if (storedToken != null &&
          storedToken.isNotEmpty &&
          challenge.isNotEmpty &&
          suppliedProof.isNotEmpty) {
        try {
          identityProofValid = DeviceIdentity(
            deviceId: remoteId,
            workspaceId: workspace,
            secret: storedToken,
          ).verifyProof(challenge, suppliedProof);
        } catch (_) {
          identityProofValid = false;
        }
      }
      final legacyTokenValid =
          suppliedToken.isNotEmpty && suppliedToken == storedToken;
      if (alreadyLinkedToThisManager &&
          storedToken != null &&
          storedToken.isNotEmpty &&
          (identityProofValid || legacyTokenValid)) {
        await _adoptDevicePairingIdentity(
          deviceId: remoteId,
          workspaceId: workspace,
          pairingToken: storedToken,
        );
        // A previously approved device must prove possession of its saved token.
        // If the first approval packet was lost, require a fresh manager approval
        // rather than silently trusting a device that only claims the same IDs.
        if (existing['deviceId']?.toString().isEmpty != false) {
          existing['deviceId'] = remoteId;
          await prefs.setStringList(
            _accountsStorageKey,
            accounts.map(jsonEncode).toList(),
          );
        }
        final trustedPermissions = await _workspaceDevicePermissions(
          remoteId,
          fallback: existing['permissions'] is List
              ? (existing['permissions'] as List)
                  .map((value) => int.tryParse(value.toString()))
                  .whereType<int>()
                  .toList()
              : [..._defaultEmployeePages],
        );
        _authorizedSyncConnections[connectionId] = remoteId;
        await _bluetoothSync.send(connectionId, {
          'type': 'authorization',
          'protocol': 1,
          'approved': true,
          'pairingToken': storedToken,
          'forceSnapshot': hello['snapshotComplete'] != true,
          'workspaceId': workspace,
          'managerUsername': authenticatedUsername.value,
          'accountId': existing['accountId']?.toString(),
          'businessSettings': _businessSettingsForSync(),
          'permissions': trustedPermissions,
        });
        if (hello['snapshotComplete'] == true)
          await _sendPendingSyncOperations(connectionId);
      } else {
        // A trusted address without the matching saved token is not silently
        // accepted. Remove stale trust and fall through to a fresh manager
        // approval, which also repairs an interrupted first pairing.
        trusted.remove(remoteId);
        await prefs.setStringList(trustedKey, trusted);
        await secureStorage.delete(key: tokenKey);
      }
      if (trusted.contains(remoteId)) return;
    }
    if (_approvalDialogsOpen.contains(remoteId) || !mounted) return;
    _approvalDialogsOpen.add(remoteId);
    final random = math.Random.secure();
    final verificationCode = (100000 + random.nextInt(900000)).toString();
    final response = Completer<bool>();
    // Expiry starts when the code is generated, not when the manager taps wait.
    final expiryTimer = Timer(const Duration(minutes: 2), () {
      if (!response.isCompleted) response.complete(false);
    });
    _pendingPairingCodes[connectionId] = verificationCode;
    _pairingResponses[connectionId] = response;
    await _bluetoothSync.send(connectionId, {
      'type': 'verificationChallenge',
      'protocol': 1,
      'purpose': enrolling ? 'newEmployee' : 'replaceDevice',
    });
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(enrolling ? 'رمز اعتماد موظف جديد' : 'رمز ربط جهاز جديد'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('الموظف: $username'),
            const SizedBox(height: 12),
            SelectableText(
              verificationCode,
              textDirection: TextDirection.ltr,
              style: const TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.bold,
                letterSpacing: 5,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'أعطِ هذا الرمز للموظف ليُدخله على جهازه. لن يتم الاعتماد إلا بعد إدخاله بشكل صحيح.',
            ),
            const SizedBox(height: 8),
            const Text(
              'الرمز صالح لهذه المحاولة فقط.',
              style: TextStyle(color: Colors.orange),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء الطلب'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('انتظار إدخال الرمز'),
          ),
        ],
      ),
    );
    bool codeValid = false;
    if (confirmed == true) {
      try {
        codeValid = await response.future.timeout(
          const Duration(minutes: 2),
          onTimeout: () => false,
        );
      } catch (_) {
        codeValid = false;
      }
    }
    expiryTimer.cancel();
    _pendingPairingCodes.remove(connectionId);
    _pairingResponses.remove(connectionId);
    _approvalDialogsOpen.remove(remoteId);
    // Revocation or disconnect may happen while the manager is waiting for
    // the employee's code. Never complete enrollment after that connection
    // has been cancelled or its live Bluetooth peer has changed.
    if (!SyncPairingPolicy.isPendingPairingStillValid(
      expectedDeviceId: remoteId,
      activeDeviceId: _syncConnectionDeviceIds[connectionId],
      expectedAddress: peerAddress,
      activeAddress: _bluetoothSync.addressFor(connectionId),
    )) {
      return;
    }
    if (confirmed != true || !codeValid) {
      await _bluetoothSync.send(connectionId, {
        'type': 'authorization',
        'protocol': 1,
        'approved': false,
        'reason': 'verificationFailed',
      });
      msg(
        codeValid
            ? 'تم إلغاء طلب الربط.'
            : 'فشل التحقق من الرمز أو انتهت صلاحيته.',
      );
      return;
    }
    if (existing.isEmpty) {
      accounts.add({
        'username': username,
        'role': 'employee',
        'active': true,
        'accountId': accountId,
        'deviceId': remoteId,
        'deviceAddress': peerAddress,
        'managerUsername': managerUsername,
        'workspaceId': workspace,
        'permissions': [..._defaultEmployeePages],
        'enrollmentPending': false,
        'createdAt': DateTime.now().toUtc().toIso8601String(),
      });
    } else {
      existing['managerUsername'] = managerUsername;
      existing['workspaceId'] = workspace;
      existing['active'] = true;
      // Preserve the permanent employee identity when a replacement phone
      // creates a fresh local account ID.
      if (!replacingDevice && accountId.isNotEmpty)
        existing['accountId'] = accountId;
      if (replacingDevice) {
        final oldDeviceId = existing['deviceId']?.toString() ?? '';
        if (oldDeviceId.isNotEmpty && oldDeviceId != remoteId) {
          await _disconnectAuthorizedDevice(oldDeviceId);
          final oldTrusted = prefs.getStringList(trustedKey) ?? <String>[];
          oldTrusted.remove(oldDeviceId);
          await prefs.setStringList(trustedKey, oldTrusted);
          await secureStorage.delete(
            key:
                'bluetooth_trusted_device_${Uri.encodeComponent(managerUsername)}_$oldDeviceId',
          );
        }
      }
      existing['deviceId'] = remoteId;
      existing['deviceAddress'] = peerAddress;
    }
    await prefs.setStringList(
      _accountsStorageKey,
      accounts.map(jsonEncode).toList(),
    );
    if (replacingDevice) {
      await prefs.remove(replacementKey);
      await prefs.remove(
        _syncPreferenceKey('pending_device_replacement_expires_at'),
      );
    }
    final latest = prefs.getStringList(trustedKey) ?? <String>[];
    if (!latest.contains(remoteId)) latest.add(remoteId);
    await prefs.setStringList(trustedKey, latest);
    final tokenRandom = math.Random.secure();
    final token = base64Url
        .encode(List<int>.generate(32, (_) => tokenRandom.nextInt(256)))
        .replaceAll('=', '');
    await secureStorage.write(key: tokenKey, value: token);
    await _adoptDevicePairingIdentity(
      deviceId: remoteId,
      workspaceId: workspace,
      pairingToken: token,
    );
    final approvedPermissions = await _workspaceDevicePermissions(
      remoteId,
      fallback: existing['permissions'] is List
          ? (existing['permissions'] as List)
              .map((value) => int.tryParse(value.toString()))
              .whereType<int>()
              .toList()
          : [..._defaultEmployeePages],
    );
    await _saveWorkspaceDevice(
      deviceId: remoteId,
      alias: existing['deviceAlias']?.toString() ??
          'موظف ${accounts.where((item) => item['role'] == 'employee').length}',
      role: 'worker',
      permissions: approvedPermissions.toSet(),
      active: true,
      markSeen: true,
    );
    _authorizedSyncConnections[connectionId] = remoteId;
    await _bluetoothSync.send(connectionId, {
      'type': 'authorization',
      'protocol': 1,
      'approved': true,
      'pairingToken': token,
      'forceSnapshot': true,
      'workspaceId': workspace,
      'managerUsername': authenticatedUsername.value,
      'accountId': existing['accountId']?.toString(),
      'businessSettings': _businessSettingsForSync(),
      'permissions': approvedPermissions,
    });
    msg(
      enrolling
          ? 'تم اعتماد حساب الموظف وإضافته إلى الشركة.'
          : 'تم اعتماد جهاز الموظف وربطه.',
    );
  }

  Future<void> _sendInitialSnapshot(String connectionId) async {
    final sections = _syncableSections.toList()..sort();
    final snapshot = <String, dynamic>{
      for (final section in sections)
        section: (data[section] ?? <Map<String, dynamic>>[])
            .map((row) => Map<String, dynamic>.from(row))
            .toList(),
    };
    final digest = sha256.convert(utf8.encode(jsonEncode(snapshot))).toString();
    final coveredOperationIds = (data['syncOutbox'] ?? <Map<String, dynamic>>[])
        .map((operation) => operation['operationId']?.toString() ?? '')
        .where((id) => id.isNotEmpty)
        .toList();
    await _bluetoothSync.send(connectionId, {
      'type': 'snapshotStart',
      'protocol': 1,
      'sections': sections,
      'sha256': digest,
      'coveredOperationIds': coveredOperationIds,
      'workspaceId': (await _currentLoginAccount())['workspaceId']?.toString(),
    });
    for (final section in sections) {
      final rows = snapshot[section] as List<Map<String, dynamic>>;
      if (rows.isEmpty) {
        await _bluetoothSync.send(connectionId, {
          'type': 'snapshotChunk',
          'protocol': 1,
          'section': section,
          'rows': <dynamic>[],
        });
      } else {
        for (var start = 0; start < rows.length; start += 15) {
          final end = (start + 15 < rows.length) ? start + 15 : rows.length;
          await _bluetoothSync.send(connectionId, {
            'type': 'snapshotChunk',
            'protocol': 1,
            'section': section,
            'rows': rows.sublist(start, end),
          });
        }
      }
    }
    await _bluetoothSync.send(connectionId, {
      'type': 'snapshotEnd',
      'protocol': 1,
    });
  }

  Future<void> _deleteManagedEmployeeAccount(
    Map<String, dynamic> employee,
  ) async {
    if (authenticatedRole.value != 'manager') return;
    final prefs = await SharedPreferences.getInstance();
    final managerUsername = authenticatedUsername.value.trim().toLowerCase();
    final manager = await _currentLoginAccount();
    final workspaceId = manager['workspaceId']?.toString().trim() ?? '';
    final employeeUsername =
        employee['username']?.toString().trim().toLowerCase() ?? '';
    final employeeWorkspace =
        employee['workspaceId']?.toString().trim() ?? '';
    final employeeManager =
        employee['managerUsername']?.toString().trim().toLowerCase() ?? '';
    if (workspaceId.isEmpty ||
        employeeUsername.isEmpty ||
        employeeWorkspace != workspaceId ||
        employeeManager != managerUsername ||
        employee['role']?.toString() != 'employee') {
      msg('تعذر حذف الموظف: الحساب لا يتبع لمساحة العمل الحالية.');
      return;
    }

    final deviceId = employee['deviceId']?.toString().trim() ?? '';
    if (deviceId.isNotEmpty) {
      await _revokeTrustedSyncDevice(deviceId);
    }

    final accounts = (prefs.getStringList(_accountsStorageKey) ?? <String>[])
        .map((raw) {
          try {
            return Map<String, dynamic>.from(jsonDecode(raw) as Map);
          } catch (_) {
            return <String, dynamic>{};
          }
        })
        .where((account) => account.isNotEmpty)
        .toList();
    final accountId = employee['accountId']?.toString() ?? '';
    accounts.removeWhere((account) {
      if (account['role']?.toString() != 'employee') return false;
      final sameWorkspace =
          account['workspaceId']?.toString().trim() == workspaceId;
      final sameManager =
          account['managerUsername']?.toString().trim().toLowerCase() ==
          managerUsername;
      if (!sameWorkspace || !sameManager) return false;
      if (accountId.isNotEmpty) {
        return account['accountId']?.toString() == accountId;
      }
      return account['username']?.toString().trim().toLowerCase() ==
          employeeUsername;
    });
    await prefs.setStringList(
      _accountsStorageKey,
      accounts.map(jsonEncode).toList(),
    );
    msg('تم حذف الموظف وإلغاء ربط جهازه بهذا النشاط.');
  }

  Future<void> _revokeTrustedSyncDevice(String deviceId) async {
    final prefs = await SharedPreferences.getInstance();
    final trusted =
        prefs.getStringList(_syncPreferenceKey('trusted_bluetooth_devices')) ??
        <String>[];
    trusted.remove(deviceId);
    await prefs.setStringList(
      _syncPreferenceKey('trusted_bluetooth_devices'),
      trusted,
    );
    const secureStorage = FlutterSecureStorage();
    await secureStorage.delete(
      key:
          'bluetooth_trusted_device_${Uri.encodeComponent(authenticatedUsername.value.trim().toLowerCase())}_$deviceId',
    );
    await _disconnectAuthorizedDevice(deviceId);
    final accounts = (prefs.getStringList(_accountsStorageKey) ?? <String>[])
        .map((raw) {
          try {
            return Map<String, dynamic>.from(jsonDecode(raw) as Map);
          } catch (_) {
            return <String, dynamic>{};
          }
        })
        .toList();
    for (final account in accounts) {
      if (account['deviceId']?.toString() == deviceId) {
        account.remove('deviceId');
        account.remove('deviceAddress');
      }
    }
    await prefs.setStringList(
      _accountsStorageKey,
      accounts.map(jsonEncode).toList(),
    );
    final registryKey = _syncPreferenceKey('workspace_devices');
    final rawDevices = prefs.getStringList(registryKey) ?? <String>[];
    final devices = <WorkspaceDevice>[];
    for (final raw in rawDevices) {
      try {
        devices.add(
          WorkspaceDevice.fromJson(
            Map<String, dynamic>.from(jsonDecode(raw) as Map),
          ),
        );
      } catch (_) {}
    }
    final registry = WorkspaceDeviceRegistry(devices);
    final registered = registry.find(deviceId);
    if (registered != null && registered.role == 'worker') {
      registry.revoke(deviceId);
      await prefs.setStringList(
        registryKey,
        registry.devices.map((item) => jsonEncode(item.toJson())).toList(),
      );
    }
    if (mounted) setState(() {});
  }

  Future<void> _disconnectAuthorizedDevice(String deviceId) async {
    final connectionIds = <String>{
      ..._authorizedSyncConnections.entries
          .where((entry) => entry.value == deviceId)
          .map((entry) => entry.key),
      ..._syncConnectionDeviceIds.entries
          .where((entry) => entry.value == deviceId)
          .map((entry) => entry.key),
    }.toList();
    for (final connectionId in connectionIds) {
      _authorizedSyncConnections.remove(connectionId);
      _syncConnectionDeviceIds.remove(connectionId);
      _approvalDialogsOpen.remove(deviceId);
      _incomingSnapshots.remove(connectionId);
      _incomingSnapshotDigests.remove(connectionId);
      _incomingSnapshotCoveredOperations.remove(connectionId);
      _syncMessageChains.remove(connectionId);
      _employeeVerificationPending.remove(connectionId);
      _pendingPairingCodes.remove(connectionId);
      final response = _pairingResponses.remove(connectionId);
      if (response != null && !response.isCompleted) {
        response.complete(false);
      }
      await _bluetoothSync.disconnect(connectionId);
    }
  }

  Future<void> _resolveSyncConflict(
    Map<String, dynamic> conflict, {
    required bool useRemote,
  }) async {
    final section = conflict['section']?.toString() ?? '';
    final recordId = conflict['recordId']?.toString() ?? '';
    if (!_syncableSections.contains(section) || recordId.isEmpty) return;
    final rows = data[section]!;
    final remote = conflict['remoteOperation'] is Map
        ? Map<String, dynamic>.from(conflict['remoteOperation'] as Map)
        : <String, dynamic>{};
    final action = remote['action']?.toString() ?? '';
    final index = rows.indexWhere(
      (row) => _syncRecordIdentity(row) == recordId,
    );
    for (final pending in data['syncOutbox'] ?? <Map<String, dynamic>>[]) {
      if (pending['status'] != 'acknowledged' &&
          pending['section']?.toString() == section &&
          pending['recordId']?.toString() == recordId) {
        pending['status'] = 'acknowledged';
        pending['superseded'] = true;
      }
    }
    final resolutionFromEmployee = authenticatedRole.value != 'manager';
    if (useRemote) {
      if (action == 'delete') {
        if (index >= 0) rows.removeAt(index);
        await _queueSyncOperation(
          action: 'delete',
          section: section,
          recordId: recordId,
          payload: {'resolvedFromConflict': true},
          conflictResolution: resolutionFromEmployee,
        );
      } else if (remote['payload'] is Map) {
        final chosen = Map<String, dynamic>.from(remote['payload'] as Map);
        if (_syncRecordIdentity(chosen).isEmpty) chosen['id'] = recordId;
        if (index >= 0) {
          rows[index] = chosen;
        } else {
          rows.add(chosen);
        }
        await _queueSyncOperation(
          action: 'upsert',
          section: section,
          recordId: recordId,
          payload: chosen,
          conflictResolution: resolutionFromEmployee,
        );
      }
    } else if (index >= 0) {
      await _queueSyncOperation(
        action: 'upsert',
        section: section,
        recordId: recordId,
        payload: rows[index],
        conflictResolution: resolutionFromEmployee,
      );
    } else {
      await _queueSyncOperation(
        action: 'delete',
        section: section,
        recordId: recordId,
        payload: {'resolvedFromConflict': true},
        conflictResolution: resolutionFromEmployee,
      );
    }
    conflict['status'] = 'resolved';
    conflict['resolution'] = useRemote ? 'remote' : 'local';
    conflict['resolvedAt'] = DateTime.now().toUtc().toIso8601String();
    await saveData();
    if (mounted) setState(() {});
  }

  Future<String> _manualSyncNow() async {
    final connections = _authorizedSyncConnections.keys.toList();
    if (connections.isEmpty) {
      return 'لا يوجد جهاز متصل ومعتمد. تحقق من اتصال البلوتوث أولاً.';
    }
    final prefs = await SharedPreferences.getInstance();
    final snapshotComplete =
        prefs.getBool(_syncPreferenceKey('initial_snapshot_complete')) == true;
    var requested = 0;
    for (final connectionId in connections) {
      try {
        // Ask the peer to run the same synchronization path used automatically.
        await _bluetoothSync.send(connectionId, {
          'type': 'syncNow',
          'protocol': 1,
        });
        if (authenticatedRole.value == 'employee' && !snapshotComplete) {
          await _bluetoothSync.send(connectionId, {
            'type': 'requestSnapshot',
            'protocol': 1,
          });
        } else {
          // The existing in-progress guard prevents overlapping manual/automatic sends.
          await _sendPendingSyncOperations(connectionId);
        }
        requested++;
      } catch (error) {
        debugPrint('Manual sync reminder failed for $connectionId: $error');
      }
    }
    if (requested == 0) {
      return 'تعذر إرسال طلب المزامنة. تحقق من اتصال البلوتوث وحاول مجدداً.';
    }
    return 'تم إرسال تذكير المزامنة إلى الجهاز المتصل. ستستمر المزامنة تلقائياً.';
  }

  Future<void> _sendPendingSyncOperations(String connectionId) async {
    if (_syncSendInProgress.contains(connectionId)) return;
    final peerId = _authorizedSyncConnections[connectionId];
    if (peerId == null) return;
    _syncSendInProgress.add(connectionId);
    try {
      if (authenticatedRole.value == 'manager') {
        final trustPrefs = await SharedPreferences.getInstance();
        if (!(trustPrefs.getStringList(
                  _syncPreferenceKey('trusted_bluetooth_devices'),
                ) ??
                <String>[])
            .contains(peerId))
          return;
        if (!await _isActiveWorkspaceWorker(peerId)) return;
      }
      final queue = data['syncOutbox'] ?? <Map<String, dynamic>>[];
      final pending = queue
          .where((op) {
            if (op['superseded'] == true) return false;
            if (authenticatedRole.value != 'manager')
              return op['status'] != 'acknowledged';
            final acknowledgedBy = (op['acknowledgedBy'] as List? ?? const [])
                .map((id) => id.toString())
                .toSet();
            return !acknowledgedBy.contains(peerId);
          })
          .take(25)
          .toList();
      if (pending.isEmpty) return;
      for (final operation in pending) {
        operation['status'] = 'sent';
        operation['attempts'] =
            (int.tryParse(operation['attempts']?.toString() ?? '') ?? 0) + 1;
        operation['lastAttemptAt'] = DateTime.now().toUtc().toIso8601String();
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _accountScopedStorageKey('syncOutbox'),
        jsonEncode(queue),
      );
      await _bluetoothSync.send(connectionId, {
        'type': 'operations',
        'protocol': 1,
        'workspaceId': (await _currentLoginAccount())['workspaceId']
            ?.toString(),
        'operations': pending,
      });
    } catch (error) {
      msg('تعذّر إرسال دفعة المزامنة؛ ستتم إعادة المحاولة تلقائياً: $error');
    } finally {
      _syncSendInProgress.remove(connectionId);
    }
  }

  Future<void> _processBluetoothSyncMessage(
    String connectionId,
    Map<String, dynamic> message,
  ) async {
    if (message['protocol'] != 1) {
      await _bluetoothSync.send(connectionId, {
        'type': 'error',
        'message': 'إصدار بروتوكول المزامنة غير متوافق',
      });
      return;
    }
    final type = message['type']?.toString();
    if (type == 'syncNow') {
      if (!_authorizedSyncConnections.containsKey(connectionId)) return;
      final prefs = await SharedPreferences.getInstance();
      final snapshotComplete =
          prefs.getBool(_syncPreferenceKey('initial_snapshot_complete')) == true;
      if (authenticatedRole.value == 'employee' && !snapshotComplete) {
        await _bluetoothSync.send(connectionId, {
          'type': 'requestSnapshot',
          'protocol': 1,
        });
      } else {
        await _sendPendingSyncOperations(connectionId);
      }
      return;
    }
    if (type == 'verificationResponse' &&
        authenticatedRole.value == 'manager') {
      final supplied = message['code']?.toString().trim() ?? '';
      final expected = _pendingPairingCodes[connectionId];
      final completer = _pairingResponses[connectionId];
      if (expected != null && completer != null && !completer.isCompleted) {
        completer.complete(
          SyncPairingPolicy.matchesVerificationCode(expected, supplied),
        );
      }
      return;
    }
    if (type == 'verificationChallenge' &&
        authenticatedRole.value == 'employee') {
      final controller = TextEditingController();
      final formKey = GlobalKey<FormState>();
      final entered = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: const Text('تأكيد ربط الجهاز'),
          content: Form(
            key: formKey,
            child: TextFormField(
              controller: controller,
              autofocus: true,
              keyboardType: TextInputType.number,
              maxLength: 6,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(
                labelText: 'أدخل رمز التحقق المكوّن من 6 أرقام',
              ),
              validator: (value) =>
                  value == null || !RegExp(r'^\d{6}$').hasMatch(value.trim())
                  ? 'أدخل الرمز المكوّن من 6 أرقام'
                  : null,
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () {
                if (formKey.currentState?.validate() == true)
                  Navigator.pop(ctx, controller.text.trim());
              },
              child: const Text('تأكيد'),
            ),
          ],
        ),
      );
      if (entered != null) {
        _employeeVerificationPending.add(connectionId);
        try {
          await _bluetoothSync.send(connectionId, {
            'type': 'verificationResponse',
            'protocol': 1,
            'code': entered,
          });
        } catch (_) {
          _employeeVerificationPending.remove(connectionId);
          rethrow;
        }
      }
      controller.dispose();
      return;
    }
    if (type == 'hello') {
      final remoteId = message['deviceId']?.toString() ?? '';
      if (remoteId.isEmpty || remoteId == await _syncDeviceId()) return;
      if (authenticatedRole.value == 'manager') {
        _syncConnectionDeviceIds[connectionId] = remoteId;
        final peerAddress = _bluetoothSync.addressFor(connectionId) ?? '';
        if (peerAddress.isEmpty) {
          await _bluetoothSync.send(connectionId, {
            'type': 'authorization',
            'protocol': 1,
            'approved': false,
            'reason': 'missingBluetoothPeerAddress',
          });
          return;
        }
        await _authorizeSyncDevice(
          connectionId,
          remoteId,
          peerAddress,
          message,
        );
      }
      return;
    }
    if (type == 'permissionsUpdate') {
      if (authenticatedRole.value != 'employee' || _authorizedSyncConnections[connectionId] != 'manager') return;
      final raw = message['permissions'];
      if (raw is! List) return;
      final permissions = raw.map((value) => int.tryParse(value.toString())).whereType<int>().where(_pagePermissionLabels.containsKey).toSet();
      final prefs = await SharedPreferences.getInstance();
      final accounts = (prefs.getStringList(_accountsStorageKey) ?? <String>[])
          .map((entry) { try { return Map<String, dynamic>.from(jsonDecode(entry) as Map); } catch (_) { return <String, dynamic>{}; } }).toList();
      final index = accounts.indexWhere((item) => item['username']?.toString().trim().toLowerCase() == authenticatedUsername.value.trim().toLowerCase());
      if (index < 0 || accounts[index]['role'] == 'manager') return;
      accounts[index]['permissions'] = permissions.toList()..sort();
      await prefs.setStringList(_accountsStorageKey, accounts.map(jsonEncode).toList());
      employeeAllowedPages.value = permissions;
      if (mounted) setState(() {});
      msg('تم تحديث صلاحيات هذا الجهاز من المدير.');
      return;
    }
    if (type == 'authorization') {
      final account = await _currentLoginAccount();
      final expectedManager =
          account['managerUsername']?.toString().trim().toLowerCase() ?? '';
      final expectedWorkspace = account['workspaceId']?.toString().trim() ?? '';
      final respondingManager =
          message['managerUsername']?.toString().trim().toLowerCase() ?? '';
      final respondingWorkspace =
          message['workspaceId']?.toString().trim() ?? '';
      const secureStorage = FlutterSecureStorage();
      final suppliedPairingToken = message['pairingToken']?.toString() ?? '';
      final savedPairingToken = await secureStorage.read(
        key: _syncPairingTokenKey(),
      );
      final verifiedThisConnection = _employeeVerificationPending.remove(
        connectionId,
      );
      final trustedReconnect = SyncPairingPolicy.isTrustedReconnect(
        expectedManager: expectedManager,
        expectedWorkspace: expectedWorkspace,
        respondingManager: respondingManager,
        respondingWorkspace: respondingWorkspace,
        savedPairingToken: savedPairingToken,
        suppliedPairingToken: suppliedPairingToken,
      );
      final firstPairingAfterChallenge =
          SyncPairingPolicy.isFirstPairingAfterChallenge(
            verifiedThisConnection: verifiedThisConnection,
            expectedManager: expectedManager,
            expectedWorkspace: expectedWorkspace,
            respondingManager: respondingManager,
            respondingWorkspace: respondingWorkspace,
          );
      if (message['approved'] == true &&
          !SyncPairingPolicy.acceptsApprovedAuthorization(
            role: authenticatedRole.value,
            respondingManager: respondingManager,
            respondingWorkspace: respondingWorkspace,
            suppliedPairingToken: suppliedPairingToken,
            trustedReconnect: trustedReconnect,
            firstPairingAfterChallenge: firstPairingAfterChallenge,
          )) {
        msg('تم رفض رسالة اعتماد غير متوقعة أو لا تطابق الشركة المرتبطة.');
        return;
      }
      if (message['approved'] == true) {
        await secureStorage.write(
          key: _syncPairingTokenKey(),
          value: suppliedPairingToken,
        );
        await _adoptDevicePairingIdentity(
          deviceId: await _syncDeviceId(),
          workspaceId: respondingWorkspace,
          pairingToken: suppliedPairingToken,
        );
        _authorizedSyncConnections[connectionId] = 'manager';
        final prefs = await SharedPreferences.getInstance();
        if (message['businessSettings'] is Map) {
          settings = {
            ...settings,
            ...Map<String, dynamic>.from(message['businessSettings'] as Map),
          };
          await prefs.setString(
            _accountScopedStorageKey('app_settings'),
            jsonEncode(settings),
          );
          appDisplayNotifier.value = Map<String, dynamic>.from(
            defaultDisplaySettings()..addAll(
              settings['displaySettings'] is Map
                  ? Map<String, dynamic>.from(settings['displaySettings'])
                  : <String, dynamic>{},
            ),
          );
        }
        if (message['workspaceId'] != null) {
          final accounts =
              (prefs.getStringList(_accountsStorageKey) ?? <String>[]).map((
                raw,
              ) {
                try {
                  return Map<String, dynamic>.from(jsonDecode(raw) as Map);
                } catch (_) {
                  return <String, dynamic>{};
                }
              }).toList();
          final index = accounts.indexWhere(
            (account) =>
                account['username']?.toString().toLowerCase() ==
                authenticatedUsername.value.trim().toLowerCase(),
          );
          if (index >= 0) {
            accounts[index]['workspaceId'] = message['workspaceId'].toString();
            accounts[index]['managerUsername'] = respondingManager;
            if (message['accountId']?.toString().isNotEmpty == true) {
              accounts[index]['accountId'] = message['accountId'].toString();
            }
            accounts[index]['enrollmentPending'] = false;
            if (message['permissions'] is List) {
              accounts[index]['permissions'] = List<dynamic>.from(
                message['permissions'] as List,
              );
              employeeAllowedPages.value = (message['permissions'] as List)
                  .map((value) => int.tryParse(value.toString()))
                  .whereType<int>()
                  .toSet();
            }
            await prefs.setStringList(
              _accountsStorageKey,
              accounts.map(jsonEncode).toList(),
            );
          }
        }
        await _bluetoothSync.send(connectionId, {
          'type': 'authorizationAck',
          'protocol': 1,
          'approved': true,
          'username': authenticatedUsername.value,
        });
        msg('تم اعتماد حسابك وربطه بجهاز المدير. جارٍ تجهيز المزامنة الأولية.');
        if (message['forceSnapshot'] == true) {
          await prefs.setBool(
            _syncPreferenceKey('initial_snapshot_complete'),
            false,
          );
          await prefs.setBool(
            _syncPreferenceKey('initial_snapshot_blocked'),
            false,
          );
        }
        if (prefs.getBool(_syncPreferenceKey('initial_snapshot_complete')) ==
            true) {
          await _sendPendingSyncOperations(connectionId);
        } else if (prefs.getBool(
              _syncPreferenceKey('initial_snapshot_blocked'),
            ) !=
            true) {
          await _bluetoothSync.send(connectionId, {
            'type': 'requestSnapshot',
            'protocol': 1,
          });
        } else {
          msg('نقل البيانات الأولي متوقف لحماية بيانات هذا الجهاز.');
        }
      } else {
        if (verifiedThisConnection) {
          await secureStorage.delete(key: _syncPairingTokenKey());
          msg(
            'لم يوافق المدير على ربط هذا الجهاز، أو أن رمز الربط لم يعد صالحاً.',
          );
        }
      }
      return;
    }
    if (type == 'businessSettingsUpdate' &&
        authenticatedRole.value == 'employee' &&
        _authorizedSyncConnections[connectionId] == 'manager') {
      final account = await _currentLoginAccount();
      final expectedWorkspace = account['workspaceId']?.toString().trim() ?? '';
      final suppliedWorkspace = message['workspaceId']?.toString().trim() ?? '';
      if (expectedWorkspace.isEmpty ||
          suppliedWorkspace != expectedWorkspace ||
          message['businessSettings'] is! Map) {
        return;
      }
      final incoming = Map<String, dynamic>.from(
        message['businessSettings'] as Map,
      );
      // Reject any legacy plaintext password field even if an older manager
      // client accidentally includes it in a settings update.
      incoming.remove('cashPassword');
      setState(() {
        settings = {...settings, ...incoming};
      });
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _accountScopedStorageKey('app_settings'),
        jsonEncode(settings),
      );
      msg('تم تحديث إعدادات الصندوق من جهاز المدير');
      return;
    }
    if (type == 'authorizationAck' && authenticatedRole.value == 'manager') {
      final peerId = _authorizedSyncConnections[connectionId];
      if (peerId != null && message['approved'] == true) {
        msg('اكتمل اعتماد الموظف بنجاح، وسيبدأ نقل البيانات الأولية.');
      } else {
        msg('وصل تأكيد ربط غير مكتمل من جهاز الموظف.');
      }
      return;
    }
    if (type == 'requestSnapshot' && authenticatedRole.value == 'manager') {
      final peerId = _authorizedSyncConnections[connectionId];
      final prefs = await SharedPreferences.getInstance();
      final trusted =
          prefs.getStringList(
            _syncPreferenceKey('trusted_bluetooth_devices'),
          ) ??
          <String>[];
      if (peerId != null && trusted.contains(peerId))
        await _sendInitialSnapshot(connectionId);
      return;
    }
    if (type == 'snapshotStart') {
      // Initial snapshots are authoritative and must flow from manager to employee only.
      if (authenticatedRole.value == 'manager' ||
          _authorizedSyncConnections[connectionId] != 'manager')
        return;
      final sections = (message['sections'] as List? ?? const [])
          .map((e) => e.toString())
          .toSet();
      final localAccount = await _currentLoginAccount();
      final expectedWorkspace =
          localAccount['workspaceId']?.toString().trim() ?? '';
      final incomingWorkspace = message['workspaceId']?.toString().trim() ?? '';
      if (expectedWorkspace.isEmpty ||
          incomingWorkspace != expectedWorkspace ||
          sections.length != _syncableSections.length ||
          !sections.containsAll(_syncableSections)) {
        await _bluetoothSync.send(connectionId, {
          'type': 'snapshotRejected',
          'protocol': 1,
          'reason': 'workspaceMismatch',
        });
        return;
      }
      _incomingSnapshots[connectionId] = {
        for (final section in sections) section: <Map<String, dynamic>>[],
      };
      _incomingSnapshotDigests[connectionId] =
          message['sha256']?.toString() ?? '';
      _incomingSnapshotCoveredOperations[connectionId] =
          (message['coveredOperationIds'] as List? ?? const [])
              .map((id) => id.toString())
              .toList();
      return;
    }
    if (type == 'snapshotChunk') {
      if (authenticatedRole.value == 'manager' ||
          _authorizedSyncConnections[connectionId] != 'manager')
        return;
      final snapshot = _incomingSnapshots[connectionId];
      final section = message['section']?.toString() ?? '';
      final rows = message['rows'];
      if (snapshot == null || !snapshot.containsKey(section) || rows is! List)
        return;
      for (final row in rows) {
        if (row is Map) snapshot[section]!.add(Map<String, dynamic>.from(row));
      }
      return;
    }
    if (type == 'snapshotEnd') {
      if (authenticatedRole.value == 'manager' ||
          _authorizedSyncConnections[connectionId] != 'manager')
        return;
      final snapshot = _incomingSnapshots.remove(connectionId);
      final expectedDigest =
          _incomingSnapshotDigests.remove(connectionId) ?? '';
      final coveredOperationIds =
          _incomingSnapshotCoveredOperations.remove(connectionId) ?? <String>[];
      if (snapshot == null ||
          snapshot.length != _syncableSections.length ||
          expectedDigest.isEmpty)
        return;
      final sortedSnapshotSections = _syncableSections.toList()..sort();
      final canonicalSnapshot = <String, dynamic>{
        for (final section in sortedSnapshotSections)
          section: snapshot[section],
      };
      final actualDigest = sha256
          .convert(utf8.encode(jsonEncode(canonicalSnapshot)))
          .toString();
      if (actualDigest != expectedDigest) {
        await _bluetoothSync.send(connectionId, {
          'type': 'snapshotRejected',
          'protocol': 1,
          'reason': 'integrityCheckFailed',
        });
        msg('فشل التحقق من سلامة نقل البيانات الأولي؛ لم تُستبدل البيانات.');
        return;
      }
      // capitalSnapshots is recalculated locally at startup, so it alone is not user-entered data.
      final hasLocalRecords =
          _syncableSections
              .where((section) => section != 'capitalSnapshots')
              .any((section) => (data[section] ?? []).isNotEmpty) ||
          (data['syncOutbox'] ?? <Map<String, dynamic>>[]).any(
            (operation) => operation['status'] != 'acknowledged',
          );
      if (hasLocalRecords) {
        final replaceLocal = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) => AlertDialog(
            title: const Text('بيانات موجودة على هذا الجهاز'),
            content: const Text(
              'وصلت نسخة البيانات الأولية من جهاز المدير، لكن هذا الجهاز يحتوي سجلات محلية أو عمليات معلقة. هل تريد استبدال سجلاته بالنسخة القادمة؟ لن يتم دمج السجلين تلقائياً، وستُوقف العمليات المحلية المعلقة عند الموافقة.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('إلغاء والحفاظ على بياناتي'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('استبدال واستعادة نسخة المدير'),
              ),
            ],
          ),
        );
        if (replaceLocal != true) {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setBool(
            _syncPreferenceKey('initial_snapshot_blocked'),
            false,
          );
          await _bluetoothSync.send(connectionId, {
            'type': 'snapshotRejected',
            'protocol': 1,
            'reason': 'localDataNotEmpty',
          });
          msg('تم إلغاء الاستعادة، وبقيت البيانات المحلية دون تغيير.');
          return;
        }
      }
      final previousSnapshot = <String, dynamic>{
        for (final section in _syncableSections)
          section: (data[section] ?? <Map<String, dynamic>>[])
              .map((row) => Map<String, dynamic>.from(row))
              .toList(),
        'syncOutbox': (data['syncOutbox'] ?? <Map<String, dynamic>>[])
            .map((row) => Map<String, dynamic>.from(row))
            .toList(),
      };
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(
        _syncPreferenceKey('initial_snapshot_complete'),
        false,
      );
      await prefs.setString(
        _syncPreferenceKey('snapshot_rollback'),
        jsonEncode(previousSnapshot),
      );
      try {
        for (final operation
            in data['syncOutbox'] ?? <Map<String, dynamic>>[]) {
          if (operation['status'] != 'acknowledged') {
            operation['status'] = 'acknowledged';
            operation['superseded'] = true;
          }
        }
        for (final section in _syncableSections) {
          data[section] = snapshot[section]!;
        }
        await saveData();
        await prefs.setBool(
          _syncPreferenceKey('initial_snapshot_complete'),
          true,
        );
        await prefs.setBool(
          _syncPreferenceKey('initial_snapshot_blocked'),
          false,
        );
        await prefs.remove(_syncPreferenceKey('snapshot_rollback'));
      } catch (error) {
        for (final section in [..._syncableSections, 'syncOutbox']) {
          data[section] = (previousSnapshot[section] as List)
              .whereType<Map>()
              .map((row) => Map<String, dynamic>.from(row))
              .toList();
          await prefs.setString(
            _accountScopedStorageKey(section),
            jsonEncode(data[section]),
          );
        }
        await prefs.setBool(
          _syncPreferenceKey('initial_snapshot_complete'),
          false,
        );
        await prefs.remove(_syncPreferenceKey('snapshot_rollback'));
        rethrow;
      }
      if (mounted) setState(() {});
      await _bluetoothSync.send(connectionId, {
        'type': 'snapshotApplied',
        'protocol': 1,
        'coveredOperationIds': coveredOperationIds,
      });
      await _sendPendingSyncOperations(connectionId);
      msg('اكتمل نقل بيانات النشاط الأولي من جهاز المدير.');
      return;
    }
    if (type == 'snapshotApplied') {
      final peerId = _authorizedSyncConnections[connectionId];
      if (authenticatedRole.value == 'manager' && peerId != null) {
        final covered = (message['coveredOperationIds'] as List? ?? const [])
            .map((id) => id.toString())
            .toSet();
        final trustedPrefs = await SharedPreferences.getInstance();
        final trusted =
            trustedPrefs.getStringList(
              _syncPreferenceKey('trusted_bluetooth_devices'),
            ) ??
            <String>[];
        if (trusted.contains(peerId) && covered.isNotEmpty) {
          for (final operation
              in data['syncOutbox'] ?? <Map<String, dynamic>>[]) {
            if (covered.contains(operation['operationId']?.toString())) {
              final acknowledgedBy =
                  (operation['acknowledgedBy'] as List? ?? const [])
                      .map((id) => id.toString())
                      .toList();
              if (!acknowledgedBy.contains(peerId)) acknowledgedBy.add(peerId);
              operation['acknowledgedBy'] = acknowledgedBy;
              operation['status'] = trusted.every(acknowledgedBy.contains)
                  ? 'acknowledged'
                  : 'pending';
            }
          }
          await saveData();
        }
        if (trusted.contains(peerId)) {
          await _markWorkspaceDeviceSynced(peerId);
        }
      }
      msg('أكد الجهاز استلام البيانات الأولية بنجاح.');
      await _sendPendingSyncOperations(connectionId);
      return;
    }
    if (type == 'snapshotRejected') {
      msg(
        'توقف نقل البيانات الأولي لحماية البيانات الموجودة على الجهاز الآخر.',
      );
      return;
    }
    if (type == 'ack') {
      final peerId = _authorizedSyncConnections[connectionId];
      if (peerId == null) return;
      if (authenticatedRole.value == 'manager') {
        final prefs = await SharedPreferences.getInstance();
        if (!(prefs.getStringList(
                  _syncPreferenceKey('trusted_bluetooth_devices'),
                ) ??
                <String>[])
            .contains(peerId))
          return;
      }
      final ids = (message['operationIds'] as List? ?? const [])
          .map((e) => e.toString())
          .toSet();
      var changed = false;
      final trustedForAck = authenticatedRole.value == 'manager'
          ? (await SharedPreferences.getInstance()).getStringList(
                  _syncPreferenceKey('trusted_bluetooth_devices'),
                ) ??
                <String>[]
          : <String>[];
      for (final operation in data['syncOutbox'] ?? <Map<String, dynamic>>[]) {
        if (!ids.contains(operation['operationId']?.toString())) continue;
        if (authenticatedRole.value == 'manager') {
          final acknowledgedBy =
              (operation['acknowledgedBy'] as List? ?? const [])
                  .map((id) => id.toString())
                  .toList();
          if (!acknowledgedBy.contains(peerId)) acknowledgedBy.add(peerId);
          operation['acknowledgedBy'] = acknowledgedBy;
          operation['status'] = trustedForAck.every(acknowledgedBy.contains)
              ? 'acknowledged'
              : 'pending';
        } else {
          operation['status'] = 'acknowledged';
        }
        operation['acknowledgedAt'] = DateTime.now().toUtc().toIso8601String();
        changed = true;
      }
      if (changed) await saveData();
      if (authenticatedRole.value == 'manager') {
        await _markWorkspaceDeviceSynced(peerId);
      }
      await _sendPendingSyncOperations(connectionId);
      return;
    }
    if (type != 'operations') return;
    if (!_authorizedSyncConnections.containsKey(connectionId)) return;

    final incoming = message['operations'];
    final localAccount = await _currentLoginAccount();
    final expectedWorkspace =
        localAccount['workspaceId']?.toString().trim() ?? '';
    final incomingWorkspace = message['workspaceId']?.toString().trim() ?? '';
    if (expectedWorkspace.isEmpty ||
        incomingWorkspace != expectedWorkspace ||
        incoming is! List) {
      msg('تم رفض عمليات المزامنة لأن مساحة العمل غير متطابقة.');
      return;
    }
    final processed = data['syncProcessed'] ?? <Map<String, dynamic>>[];
    final processedIds = processed
        .map((e) => e['operationId']?.toString())
        .whereType<String>()
        .toSet();
    final acknowledgements = <String>[];
    var changed = false;
    final prefs = await SharedPreferences.getInstance();
    final trustedDeviceIds =
        prefs.getStringList(_syncPreferenceKey('trusted_bluetooth_devices')) ??
        <String>[];
    final connectionPeerId = _authorizedSyncConnections[connectionId];

    for (final raw in incoming) {
      if (raw is! Map) continue;
      final operation = Map<String, dynamic>.from(raw);
      final operationId = operation['operationId']?.toString() ?? '';
      final section = operation['section']?.toString() ?? '';
      final recordId = operation['recordId']?.toString() ?? '';
      final action = operation['action']?.toString() ?? '';
      final remoteDeviceId = operation['deviceId']?.toString() ?? '';
      if (operationId.isEmpty ||
          recordId.isEmpty ||
          remoteDeviceId.isEmpty ||
          !_syncableSections.contains(section) ||
          !['upsert', 'delete'].contains(action))
        continue;
      if (authenticatedRole.value == 'manager' &&
          (connectionPeerId == null ||
              remoteDeviceId != connectionPeerId ||
              !trustedDeviceIds.contains(connectionPeerId) ||
              !await _isActiveWorkspaceWorker(connectionPeerId)))
        continue;
      if (processedIds.contains(operationId)) {
        acknowledgements.add(operationId);
        continue;
      }

      final localPendingConflict = operation['conflictResolution'] == true
          ? false
          : (data['syncOutbox'] ?? <Map<String, dynamic>>[]).any((local) {
              final acknowledgedBy =
                  (local['acknowledgedBy'] as List? ?? const [])
                      .map((id) => id.toString())
                      .toSet();
              return local['status'] != 'acknowledged' &&
                  local['section']?.toString() == section &&
                  local['recordId']?.toString() == recordId &&
                  local['deviceId']?.toString() != remoteDeviceId &&
                  !acknowledgedBy.contains(remoteDeviceId);
            });

      if (localPendingConflict) {
        (data['syncConflicts'] ??= <Map<String, dynamic>>[]).add({
          'operationId': operationId,
          'section': section,
          'recordId': recordId,
          'remoteOperation': operation,
          'detectedAt': DateTime.now().toUtc().toIso8601String(),
          'status': 'unresolved',
        });
      } else {
        if (authenticatedRole.value == 'manager' &&
            operation['conflictResolution'] == true) {
          for (final pending
              in data['syncOutbox'] ?? <Map<String, dynamic>>[]) {
            if (pending['status'] != 'acknowledged' &&
                pending['section']?.toString() == section &&
                pending['recordId']?.toString() == recordId) {
              pending['status'] = 'acknowledged';
              pending['superseded'] = true;
            }
          }
        }
        final rows = data[section];
        if (rows is! List<Map<String, dynamic>>) continue;
        final index = rows.indexWhere(
          (row) => _syncRecordIdentity(row) == recordId,
        );
        if (action == 'delete') {
          if (section == 'purchases' || section == 'sales') {
            // Invoice deletes must remove every item row belonging to the invoice.
            rows.removeWhere(
              (row) => row['invoiceId']?.toString() == recordId ||
                  _syncRecordIdentity(row) == recordId,
            );
          } else if (index >= 0) {
            rows.removeAt(index);
          }
          if (authenticatedRole.value == 'manager') {
            await _queueRelayedSyncOperation(
              action: 'delete',
              section: section,
              recordId: recordId,
              payload: operation['payload'] ?? {'relayedDelete': true},
              sourceDeviceId: remoteDeviceId,
            );
          }
        } else {
          final payload = operation['payload'];
          if (payload is! Map) continue;
          final record = Map<String, dynamic>.from(payload);
          if (section == 'purchases' || section == 'sales') {
            final rawInvoiceRows = record['rows'];
            if (rawInvoiceRows is List) {
              final invoiceId = record['invoiceId']?.toString().trim().isNotEmpty == true
                  ? record['invoiceId'].toString()
                  : recordId;
              final invoiceRows = rawInvoiceRows
                  .whereType<Map>()
                  .map((rawRow) {
                    final row = Map<String, dynamic>.from(rawRow);
                    final sharedFields = [
                      'invoiceId',
                      'invoiceNumber',
                      'date',
                      'party',
                      'payment',
                      'paidAmount',
                      'totalPaidAmount',
                      'previousDebtPaidAmount',
                      'invoiceBalance',
                      'balance',
                      'discountAmount',
                      'netTotal',
                      'previousBalance',
                      'invoiceTotal',
                      'createdAt',
                      'createdBy',
                      'createdByRole',
                      'createdByDeviceId',
                    ];
                    row['invoiceId'] ??= invoiceId;
                    for (final field in sharedFields) {
                      if (row[field] == null && record[field] != null) {
                        row[field] = record[field];
                      }
                    }
                    return row;
                  })
                  .toList();
              if (invoiceRows.isEmpty) continue;

              // The wire format is one invoice envelope containing many rows.
              // Local storage and invoiceGroups expect one record per item row.
              rows.removeWhere(
                (row) => row['invoiceId']?.toString() == invoiceId ||
                    _syncRecordIdentity(row) == recordId,
              );
              rows.addAll(invoiceRows);
              record['invoiceId'] = invoiceId;
              record['rows'] = invoiceRows;
            } else {
              // Backward compatibility for older clients sending a single row.
              if (_syncRecordIdentity(record).isEmpty) record['id'] = recordId;
              if (index >= 0) {
                rows[index] = record;
              } else {
                rows.add(record);
              }
            }
          } else {
            if (_syncRecordIdentity(record).isEmpty) record['id'] = recordId;
            if (index >= 0) {
              rows[index] = record;
            } else {
              rows.add(record);
            }
          }
          if (authenticatedRole.value == 'manager') {
            await _queueRelayedSyncOperation(
              action: 'upsert',
              section: section,
              recordId: recordId,
              payload: record,
              sourceDeviceId: remoteDeviceId,
            );
          }
        }
      }

      processed.add({
        'operationId': operationId,
        'deviceId': remoteDeviceId,
        'processedAt': DateTime.now().toUtc().toIso8601String(),
      });
      processedIds.add(operationId);
      acknowledgements.add(operationId);
      changed = true;
    }

    if (changed) {
      await saveData();
      if (mounted) setState(() {});
    }
    if (acknowledgements.isNotEmpty) {
      await _bluetoothSync.send(connectionId, {
        'type': 'ack',
        'protocol': 1,
        'operationIds': acknowledgements,
      });
    }
    if (authenticatedRole.value == 'manager') {
      for (final peerConnectionId in _authorizedSyncConnections.keys.toList()) {
        await _sendPendingSyncOperations(peerConnectionId);
      }
    } else {
      await _sendPendingSyncOperations(connectionId);
    }
  }

  /// Persists the device-centric registry alongside the existing pairing data.
  /// The account records remain untouched during this migration phase.
  Future<void> _renameWorkspaceDevice(String deviceId, String alias) async {
    final prefs = await SharedPreferences.getInstance();
    final key = _syncPreferenceKey('workspace_devices');
    final raw = prefs.getStringList(key) ?? <String>[];
    final devices = <WorkspaceDevice>[];
    for (final entry in raw) { try { devices.add(WorkspaceDevice.fromJson(Map<String, dynamic>.from(jsonDecode(entry) as Map))); } catch (_) {} }
    final registry = WorkspaceDeviceRegistry(devices);
    final current = registry.find(deviceId);
    if (current == null || current.role == 'server') return;
    registry.rename(deviceId, alias);
    await prefs.setStringList(key, registry.devices.map((item) => jsonEncode(item.toJson())).toList());
  }

  Future<bool> _isActiveWorkspaceWorker(String deviceId) async {
    if (deviceId.trim().isEmpty) return false;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_syncPreferenceKey('workspace_devices')) ??
        <String>[];
    for (final entry in raw) {
      try {
        final device = WorkspaceDevice.fromJson(
          Map<String, dynamic>.from(jsonDecode(entry) as Map),
        );
        if (device.deviceId == deviceId) {
          return device.role == 'worker' && device.active;
        }
      } catch (_) {}
    }
    return false;
  }

  Future<List<int>> _workspaceDevicePermissions(
    String deviceId, {
    List<int> fallback = const <int>[],
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_syncPreferenceKey('workspace_devices')) ??
        <String>[];
    for (final entry in raw) {
      try {
        final device = WorkspaceDevice.fromJson(
          Map<String, dynamic>.from(jsonDecode(entry) as Map),
        );
        if (device.deviceId == deviceId &&
            device.role == 'worker' &&
            device.active) {
          return device.permissions.toList()..sort();
        }
      } catch (_) {}
    }
    return fallback;
  }

  Future<void> _markWorkspaceDeviceSynced(String deviceId) async {
    if (deviceId.trim().isEmpty || authenticatedRole.value != 'manager') return;
    final prefs = await SharedPreferences.getInstance();
    final key = _syncPreferenceKey('workspace_devices');
    final raw = prefs.getStringList(key) ?? <String>[];
    final devices = <WorkspaceDevice>[];
    for (final entry in raw) {
      try {
        devices.add(
          WorkspaceDevice.fromJson(
            Map<String, dynamic>.from(jsonDecode(entry) as Map),
          ),
        );
      } catch (_) {}
    }
    final registry = WorkspaceDeviceRegistry(devices);
    final device = registry.find(deviceId);
    if (device == null || device.role != 'worker' || !device.active) return;
    final now = DateTime.now().toUtc();
    final updated = device.copyWith(lastSeenAt: now, lastSyncAt: now);
    await prefs.setStringList(
      key,
      registry.devices
          .map((item) => jsonEncode(
                item.deviceId == deviceId ? updated.toJson() : item.toJson(),
              ))
          .toList(),
    );
  }

  Future<void> _updateWorkspaceDevicePermissions(
    String deviceId,
    Set<int> permissions,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final registryKey = _syncPreferenceKey('workspace_devices');
    final devices = (prefs.getStringList(registryKey) ?? <String>[])
        .map((raw) {
          try {
            return WorkspaceDevice.fromJson(
              Map<String, dynamic>.from(jsonDecode(raw) as Map),
            );
          } catch (_) {
            return null;
          }
        })
        .whereType<WorkspaceDevice>()
        .toList();
    final registry = WorkspaceDeviceRegistry(devices);
    final device = registry.find(deviceId);
    if (device == null || device.role != 'worker' || !device.active) return;

    final sorted = permissions
        .where(_pagePermissionLabels.containsKey)
        .toList()
      ..sort();

    // The device registry is authoritative; the legacy employee account is
    // updated only as a compatibility mirror during the migration.
    registry.setPermissions(deviceId, sorted.toSet());
    await prefs.setStringList(
      registryKey,
      registry.devices.map((item) => jsonEncode(item.toJson())).toList(),
    );

    final accounts = (prefs.getStringList(_accountsStorageKey) ?? <String>[])
        .map((raw) {
          try {
            return Map<String, dynamic>.from(jsonDecode(raw) as Map);
          } catch (_) {
            return <String, dynamic>{};
          }
        })
        .where((account) => account.isNotEmpty)
        .toList();
    final accountIndex = accounts.indexWhere(
      (account) => account['deviceId']?.toString() == deviceId,
    );
    if (accountIndex >= 0) {
      accounts[accountIndex]['permissions'] = sorted;
      await prefs.setStringList(
        _accountsStorageKey,
        accounts.map(jsonEncode).toList(),
      );
    }

    var delivered = false;
    for (final entry in _authorizedSyncConnections.entries.toList()) {
      if (entry.value == deviceId) {
        try {
          await _bluetoothSync.send(entry.key, {
            'type': 'permissionsUpdate',
            'protocol': 1,
            'permissions': sorted,
          });
          delivered = true;
        } catch (_) {
          // Keep the registry update; the next authorized sync can retry it.
        }
      }
    }
    msg(
      delivered
          ? 'تم حفظ صلاحيات الجهاز وإرسالها إليه.'
          : 'تم حفظ صلاحيات الجهاز، وستصل إليه عند الاتصال القادم.',
    );
  }

  Future<void> _saveWorkspaceDevice({
    required String deviceId,
    required String alias,
    required String role,
    Set<int> permissions = const <int>{},
    bool active = true,
    bool markSeen = false,
    bool markSynced = false,
  }) async {
    if (deviceId.trim().isEmpty || (role != 'server' && role != 'worker')) {
      throw ArgumentError('Invalid workspace device identity');
    }
    final prefs = await SharedPreferences.getInstance();
    final key = _syncPreferenceKey('workspace_devices');
    final raw = prefs.getStringList(key) ?? <String>[];
    final devices = <WorkspaceDevice>[];
    for (final entry in raw) {
      try {
        devices.add(
          WorkspaceDevice.fromJson(
            Map<String, dynamic>.from(jsonDecode(entry) as Map),
          ),
        );
      } catch (_) {
        // Ignore malformed legacy entries; valid device records are preserved.
      }
    }
    final registry = WorkspaceDeviceRegistry(devices);
    final existing = registry.find(deviceId);
    final now = DateTime.now().toUtc();
    final device = WorkspaceDevice(
      deviceId: deviceId,
      alias: alias.trim().isEmpty
          ? (role == 'server' ? 'الجهاز الرئيسي' : 'جهاز موظف')
          : alias.trim(),
      role: role,
      permissions: permissions.isEmpty && existing != null
          ? existing.permissions
          : permissions,
      active: active,
      createdAt: existing?.createdAt ?? now,
      lastSeenAt: markSeen ? now : existing?.lastSeenAt,
      lastSyncAt: markSynced ? now : existing?.lastSyncAt,
    );
    final updated = <WorkspaceDevice>[
      for (final item in registry.devices)
        if (item.deviceId != deviceId) item,
      device,
    ];
    await prefs.setStringList(
      key,
      updated.map((item) => jsonEncode(item.toJson())).toList(),
    );
  }

  Future<void> _adoptDevicePairingIdentity({
    required String deviceId,
    required String workspaceId,
    required String pairingToken,
  }) async {
    if (deviceId.trim().isEmpty ||
        workspaceId.trim().isEmpty ||
        pairingToken.trim().isEmpty) {
      throw ArgumentError('بيانات هوية الجهاز غير مكتملة.');
    }
    final repository = DeviceIdentityRepository(FlutterDeviceSecretStore());
    await repository.adoptApprovedSecret(
      deviceId: deviceId,
      workspaceId: workspaceId,
      secret: pairingToken,
    );
  }

  Future<String> _syncDeviceId() async {
    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString('sync_device_id') ?? '';
    if (id.isEmpty) {
      try {
        id = (await const AndroidId().getId())?.trim() ?? '';
      } catch (_) {}
      if (id.isEmpty) {
        final random = math.Random.secure();
        id = List<int>.generate(
          16,
          (_) => random.nextInt(256),
        ).map((v) => v.toRadixString(16).padLeft(2, '0')).join();
      }
      await prefs.setString('sync_device_id', id);
    }
    if (authenticatedRole.value == 'manager') {
      await _saveWorkspaceDevice(
        deviceId: id,
        alias: 'الجهاز الرئيسي',
        role: 'server',
        active: true,
        markSeen: true,
      );
    }
    return id;
  }

  // هذا الطابور ليس اتصال Bluetooth بحد ذاته؛ إنه سجل إرسال دائم
  // بعمليات كاملة ومعرّفات تمنع تطبيق العملية نفسها مرتين عند الاستقبال.
  Future<void> _queueSyncOperation({
    required String action,
    required String section,
    required String recordId,
    required dynamic payload,
    bool conflictResolution = false,
  }) async {
    if (section == 'auditLog' || section == 'syncOutbox') return;
    final queue = data['syncOutbox'];
    if (queue == null) return;
    final deviceId = await _syncDeviceId();
    final now = DateTime.now().toUtc();
    final randomPart = math.Random.secure().nextInt(0x7fffffff);
    queue.add(<String, dynamic>{
      'operationId': '$deviceId-${now.microsecondsSinceEpoch}-$randomPart',
      'deviceId': deviceId,
      'action': action, // upsert أو delete
      'section': section,
      'recordId': recordId,
      'payload': payload,
      'actor': _auditActor(),
      'actorRole': authenticatedRole.value,
      'createdAt': now.toIso8601String(),
      'status': 'pending',
      'attempts': 0,
      if (conflictResolution) 'conflictResolution': true,
    });
    if (queue.length > 2000) {
      // لا نحذف عمليات غير مؤكدة الإرسال تلقائياً حتى لا نفقد بيانات.
      final acknowledged = queue
          .where((op) => op['status'] == 'acknowledged')
          .toList();
      final removable = acknowledged.length
          .clamp(0, queue.length - 2000)
          .toInt();
      if (removable > 0) {
        for (final op in acknowledged.take(removable)) {
          queue.remove(op);
        }
      }
    }
  }

  Future<void> _queueRelayedSyncOperation({
    required String action,
    required String section,
    required String recordId,
    required dynamic payload,
    required String sourceDeviceId,
  }) async {
    await _queueSyncOperation(
      action: action,
      section: section,
      recordId: recordId,
      payload: payload,
    );
    final queue = data['syncOutbox'] ?? <Map<String, dynamic>>[];
    if (queue.isEmpty) return;
    final relayed = queue.last;
    final acknowledgedBy = <String>[sourceDeviceId];
    relayed['acknowledgedBy'] = acknowledgedBy;
    final prefs = await SharedPreferences.getInstance();
    final trusted =
        prefs.getStringList(_syncPreferenceKey('trusted_bluetooth_devices')) ??
        <String>[];
    relayed['status'] = trusted.every(acknowledgedBy.contains)
        ? 'acknowledged'
        : 'pending';
  }

  Future<void> addRecord(String key, Map<String, dynamic> record) async {
    final requiredPage = <String, int>{
      'purchases': 1,
      'items': 14,
      'expenses': 7,
      'debts': 8,
      'cashMovements': 9,
      'customers': 12,
      'suppliers': 13,
      'stockIssues': 17,
      'stockAdjustments': 10,
      'debtPayments': 8,
    }[key];
    if (requiredPage != null && !hasPagePermission(requiredPage)) {
      msg('ليس لديك صلاحية لتنفيذ هذه العملية');
      return;
    }
    final actor = _auditActor();
    final deviceId = await _syncDeviceId();
    final auditedRecord = <String, dynamic>{
      ...record,
      'createdBy': actor,
      'createdByRole': authenticatedRole.value,
      'createdByDeviceId': deviceId,
    };
    setState(() {
      data[key]!.add(auditedRecord);
      _appendAudit(
        'إضافة',
        key,
        recordId:
            record['id']?.toString() ??
            record['invoiceId']?.toString() ??
            record['expenseId']?.toString(),
        deviceId: deviceId,
        details: {
          'record': Map<String, dynamic>.from(auditedRecord),
          if (record['invoiceId'] != null) 'invoiceId': record['invoiceId'],
        },
      );
    });
    final savedRecord = Map<String, dynamic>.from(auditedRecord);
    final recordId =
        savedRecord['id']?.toString() ??
        savedRecord['invoiceId']?.toString() ??
        savedRecord['expenseId']?.toString() ??
        savedRecord['issueId']?.toString() ??
        savedRecord['adjustmentId']?.toString() ??
        'row-${DateTime.now().microsecondsSinceEpoch}';
    await _queueSyncOperation(
      action: 'upsert',
      section: key,
      recordId: recordId,
      payload: savedRecord,
    );
    await saveData();
  }

  Future<void> deleteRecord(String key, int index) async {
    final requiredPage = <String, int>{
      'purchases': 1,
      'items': 14,
      'expenses': 7,
      'debts': 8,
      'cashMovements': 9,
      'customers': 12,
      'suppliers': 13,
      'stockIssues': 17,
      'stockAdjustments': 10,
      'debtPayments': 8,
    }[key];
    if (requiredPage != null && !hasPagePermission(requiredPage)) {
      msg('ليس لديك صلاحية لتنفيذ هذه العملية');
      return;
    }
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
      if (index < 0 || index >= data[key]!.length) return;
      final removed = Map<String, dynamic>.from(data[key]![index]);
      final deviceId = await _syncDeviceId();
      Map<String, dynamic>? linkedAdjustmentExpense;
      if (key == 'stockAdjustments') {
        final adjustmentId = removed['adjustmentId']?.toString() ?? '';
        if (adjustmentId.isNotEmpty) {
          final linkedIndex = data['expenses']!.indexWhere(
            (expense) =>
                expense['isStockAdjustment'] == true &&
                expense['expenseId']?.toString() == adjustmentId,
          );
          if (linkedIndex >= 0) {
            linkedAdjustmentExpense = Map<String, dynamic>.from(
              data['expenses']![linkedIndex],
            );
            data['expenses']!.removeAt(linkedIndex);
          }
        }
      }
      setState(() {
        data[key]!.removeAt(index);
        _appendAudit(
          'حذف',
          key,
          recordId:
              removed['id']?.toString() ??
              removed['invoiceId']?.toString() ??
              removed['adjustmentId']?.toString(),
          deviceId: deviceId,
          details: {
            'deletedRecord': removed,
            if (removed['invoiceNumber'] != null)
              'invoiceNumber': removed['invoiceNumber'],
            if (linkedAdjustmentExpense != null)
              'linkedWasteExpense': linkedAdjustmentExpense,
          },
        );
        if (linkedAdjustmentExpense != null) {
          _appendAudit(
            'حذف مصروف تلف مرتبط بتسوية جرد',
            'expenses',
            recordId: linkedAdjustmentExpense['expenseId']?.toString(),
          );
        }
      });
      final removedId =
          removed['id']?.toString() ??
          removed['invoiceId']?.toString() ??
          removed['expenseId']?.toString() ??
          removed['issueId']?.toString() ??
          removed['adjustmentId']?.toString() ??
          'row-${DateTime.now().microsecondsSinceEpoch}';
      await _queueSyncOperation(
        action: 'delete',
        section: key,
        recordId: removedId,
        payload: {'deletedRecord': removed},
      );
      if (linkedAdjustmentExpense != null) {
        await _queueSyncOperation(
          action: 'delete',
          section: 'expenses',
          recordId:
              linkedAdjustmentExpense['expenseId']?.toString() ?? removedId,
          payload: {'deletedRecord': linkedAdjustmentExpense},
        );
      }
      await saveData();
    }
  }

  // ---------------- النماذج العامة ----------------

  Future<String?> scanBarcode() async {
    return showDialog<String>(
      context: context,
      builder: (scannerContext) => AlertDialog(
        title: const Text('مسح الباركود'),
        content: SizedBox(
          width: 360,
          height: 320,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: MobileScanner(
              onDetect: (capture) {
                if (capture.barcodes.isEmpty) return;
                final value = capture.barcodes.first.rawValue?.trim();
                if (value == null || value.isEmpty) return;
                Navigator.of(scannerContext).pop(value);
              },
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(scannerContext),
            child: const Text('إلغاء'),
          ),
        ],
      ),
    );
  }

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
      controllers[field.key] = TextEditingController(text: field.initial ?? '');
      values[field.key] = field.initial ?? '';
    }

    void updateAutoPrice(StateSetter refresh) {
      if (autoPriceField == null ||
          autoPriceTarget == null ||
          priceResolver == null)
        return;

      final name = values[autoPriceField] ?? '';
      final type = autoTypeField == null ? '' : values[autoTypeField] ?? '';

      final price = priceResolver(name, type);
      controllers[autoPriceTarget]?.text = price == 0 ? '' : price.toString();
      values[autoPriceTarget] = price == 0 ? '' : price.toString();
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
                          Text(
                            field.label,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF555555),
                            ),
                          ),
                          const SizedBox(height: 7),
                          InkWell(
                            onTap: () async {
                              final initial =
                                  DateTime.tryParse(values[field.key] ?? '') ??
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
                                  values[field.key] = picked
                                      .toIso8601String()
                                      .substring(0, 10);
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
                          Text(
                            field.label,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF555555),
                            ),
                          ),
                          const SizedBox(height: 7),
                          Row(
                            children: [
                              Expanded(
                                child: searchableDropdownField(
                                  value:
                                      field.options!.contains(values[field.key])
                                      ? values[field.key]
                                      : null,
                                  options: field.options!,
                                  decoration: const InputDecoration(
                                    border: OutlineInputBorder(),
                                    contentPadding: EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 12,
                                    ),
                                  ),
                                  onChanged: (v) {
                                    if (v == null) return;
                                    refresh(() {
                                      values[field.key] = v;
                                    });
                                    if (field.key == autoPriceField ||
                                        field.key == autoTypeField)
                                      updateAutoPrice(refresh);
                                  },
                                ),
                              ),
                              if (field.onAdd != null) ...[
                                const SizedBox(width: 6),
                                IconButton.filledTonal(
                                  tooltip: 'إضافة عنصر جديد',
                                  onPressed: () async {
                                    final added = await field.onAdd!();
                                    if (added == null || added.trim().isEmpty)
                                      return;
                                    if (!field.options!.contains(added))
                                      field.options!.add(added);
                                    refresh(() {
                                      values[field.key] = added;
                                    });
                                    if (field.key == autoPriceField ||
                                        field.key == autoTypeField)
                                      updateAutoPrice(refresh);
                                  },
                                  icon: const Icon(Icons.add),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    );
                  }

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          field.label,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF555555),
                          ),
                        ),
                        const SizedBox(height: 7),
                        TextField(
                          controller: controllers[field.key],
                          keyboardType: field.numeric
                              ? const TextInputType.numberWithOptions(
                                  decimal: true,
                                )
                              : TextInputType.text,
                          decoration: InputDecoration(
                            border: const OutlineInputBorder(),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 12,
                            ),
                            suffixIcon: field.isBarcode
                                ? IconButton(
                                    tooltip: 'مسح الباركود بالكاميرا',
                                    icon: const Icon(Icons.qr_code_scanner),
                                    onPressed: () async {
                                      final code = await scanBarcode();
                                      if (code == null) return;
                                      controllers[field.key]!.text = code;
                                      values[field.key] = code;
                                      refresh(() {});
                                    },
                                  )
                                : null,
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
                    values[field.key] = controllers[field.key]!.text.trim();
                  }

                  if (field.required &&
                      (values[field.key] ?? '').trim().isEmpty) {
                    msg('يرجى إدخال ${field.label}');
                    return;
                  }
                }

                Navigator.pop(dialogContext, Map<String, String>.from(values));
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
    if (const [
      'raw',
      'ready',
      'manufactured',
      'packaging',
      'خام',
      'جاهز',
      'مصنّع',
      'مصنع',
      'تغليف',
    ].contains(value))
      return 'عام';
    final normalized = value?.toString().trim() ?? '';
    return normalized.isEmpty ? 'عام' : normalized;
  }

  double stock(String name, String type) {
    double quantity = 0;

    for (final p in data['purchases']!) {
      if (p['name'] != name || normalizeType(p['type']) != type) continue;

      quantity += p.containsKey('baseQuantity')
          ? n(p['baseQuantity'])
          : n(p['quantity']);
    }

    for (final s in data['sales']!) {
      if (s['name'] == name && normalizeType(s['type']) == type) {
        quantity -= s.containsKey('baseQuantity')
            ? n(s['baseQuantity'])
            : n(s['quantity']);
      }
    }

    for (final issue in data['stockIssues']!) {
      if (issue['name'] == name && normalizeType(issue['type']) == type) {
        quantity -= n(issue['baseQuantity'] ?? issue['quantity']);
      }
    }

    // تسويات الجرد: الفرق الموجب يزيد الرصيد والسالب يخفضه.
    for (final adjustment in data['stockAdjustments']!) {
      if (adjustment['name'] == name &&
          normalizeType(adjustment['type']) == type) {
        quantity += n(adjustment['deltaBaseQuantity']);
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
        'unit': p['baseUnit'] ?? p['unit'] ?? defaultUnit,
      };
    }

    for (final item in data['items']!) {
      final type = normalizeType(item['type']);
      result['${item['name']}|$type'] = {
        'name': item['name'],
        'type': type,
        'unit': item['unit'] ?? defaultUnit,
        'minStock': n(item['minStock']),
      };
    }

    return result.values.toList();
  }

  List<Map<String, dynamic>> itemUnits(Map<String, dynamic>? item) {
    if (item == null) return [];
    final base = item['unit']?.toString() ?? defaultUnit;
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

  Map<String, dynamic>? findItemByBarcode(String barcode) {
    final normalized = barcode.trim();
    if (normalized.isEmpty) return null;
    for (final item in data['items']!.reversed) {
      if ((item['barcode'] ?? '').toString().trim() == normalized) {
        return item;
      }
    }
    return null;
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
    final matching = data['items']!.where(
      (e) => e['name'] == name && normalizeType(e['type']) == type,
    );

    if (matching.isNotEmpty) {
      return n(matching.last['purchasePrice']);
    }

    return latestPurchasePrice(name, type);
  }

  double defaultSalePrice(String name, String type) {
    final matching = data['items']!.where(
      (e) => e['name'] == name && normalizeType(e['type']) == type,
    );

    if (matching.isNotEmpty) {
      return n(matching.last['salePrice']);
    }

    return unitCost(name, type);
  }

  double latestPurchasePrice(String name, String type) {
    for (final p in data['purchases']!.reversed) {
      if (p['name'] == name && normalizeType(p['type']) == type) {
        final factor = n(p['unitFactor']);
        return n(p['price']) * (factor > 0 ? factor : 1);
      }
    }
    return 0;
  }

  double unitCost(String name, String type) => latestPurchasePrice(name, type);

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
        final groupKey = id.isNotEmpty
            ? '$keyName:$id'
            : '$keyName:legacy:$legacyKey';
        groups.putIfAbsent(
          groupKey,
          () => {
            'keyName': keyName,
            'id': id,
            'date':
                parseDate(row['createdAt'] ?? row['date']) ??
                DateTime.fromMillisecondsSinceEpoch(0),
            'firstIndex': index,
            'rows': <Map<String, dynamic>>[],
          },
        );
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
        if (note.startsWith('فاتورة مبيعات رقم ') ||
            note.startsWith('فاتورة مشتريات رقم ')) {
          debt['note'] = note.replaceFirst(
            RegExp(r'رقم\s+\d+'),
            'رقم ${numberById[id]}',
          );
        }
      }
    }
  }

  String newInvoiceId(String prefix) =>
      '$prefix-${DateTime.now().microsecondsSinceEpoch}';

  List<Map<String, dynamic>> availableItemsForInvoice({required bool sale}) {
    final result = <String, Map<String, dynamic>>{};
    for (final item in stockItems) {
      final type = normalizeType(item['type']);
      result['${item['name']}|$type'] = Map<String, dynamic>.from(item);
    }
    for (final item in data['items']!) {
      final type = normalizeType(item['type']);
      result['${item['name']}|$type'] = {
        'name': item['name'],
        'type': type,
        'unit': item['unit'] ?? 'قطعة',
      };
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
    final discountController = TextEditingController(
      text: (initialInvoice?['discountAmount'] ?? 0).toString(),
    );
    final parties =
        (data[sale ? 'customers' : 'suppliers'] ?? <Map<String, dynamic>>[])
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
    if (existingParty != null &&
        existingParty.trim().isNotEmpty &&
        !parties.contains(existingParty)) {
      parties.insert(0, existingParty);
    }
    String? selectedParty =
        initialInvoice?['party']?.toString() ?? defaultParty;
    String? selectedChoice;
    String? selectedUnit;
    String payment =
        initialInvoice?['payment']?.toString() ??
        (sale
                ? settings['defaultSalePayment']
                : settings['defaultPurchasePayment'])
            ?.toString() ??
        'نقدي';
    if (sale && selectedParty == 'زبون نقدي') payment = 'نقدي';
    partyController.text = selectedParty;
    int pageIndex = 0;
    bool scannerActive = false;
    int scannedBarcodeCount = 0;
    bool scanSuccessFlash = false;
    // لا تقبل الرمز نفسه مرة أخرى إلا بعد اختفائه فعلياً عن إطار الكاميرا.
    String? latchedInvoiceBarcode;
    int emptyInvoiceBarcodeFrames = 0;
    final invoiceScannerController = MobileScannerController(
      // نعتمد الحماية الزمنية أدناه بدلاً من noDuplicates حتى يمكن
      // إعادة مسح الصنف نفسه بعد إبعاده عن الكاميرا ثم إظهاره مجدداً.
      detectionSpeed: DetectionSpeed.normal,
    );
    bool paidTouched = false;
    final lines = <Map<String, dynamic>>[];
    final initialRows = initialInvoice?['rows'];
    if (initialRows is List) {
      for (final row in initialRows) {
        if (row is Map) lines.add(Map<String, dynamic>.from(row));
      }
    }
    final displayedInvoiceNumber =
        initialInvoice?['invoiceNumber'] ??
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
              : (findItem(
                          chosenItem['name'].toString(),
                          normalizeType(chosenItem['type']),
                        ) ==
                        null
                    ? <Map<String, dynamic>>[
                        {
                          'name': chosenItem['unit']?.toString() ?? defaultUnit,
                          'factor': 1.0,
                        },
                      ]
                    : itemUnits(
                        findItem(
                          chosenItem['name'].toString(),
                          normalizeType(chosenItem['type']),
                        ),
                      ));
          final activeUnit =
              selectedUnit ?? chosenItem?['unit']?.toString() ?? '';
          final activeFactor = chosenItem == null
              ? 1.0
              : unitFactor(
                  findItem(
                    chosenItem['name'].toString(),
                    normalizeType(chosenItem['type']),
                  ),
                  activeUnit,
                );
          final entryTotal = quantity * price;
          final invoiceTotal = lines.fold<double>(
            0,
            (s, e) => s + n(e['total']),
          );
          final discountValue = sale
              ? n(discountController.text).clamp(0.0, invoiceTotal).toDouble()
              : 0.0;
          final netInvoiceTotal = (invoiceTotal - discountValue)
              .clamp(0.0, double.infinity)
              .toDouble();
          if (sale && (payment == 'نقدي' || selectedParty == 'زبون نقدي')) {
            // تبقى آلية فاتورة المبيعات النقدية كما هي، مع اعتماد الصافي بعد الحسم.
            paidTouched = false;
            paidController.text = netInvoiceTotal.toString();
          } else if (!sale && payment == 'نقدي') {
            // فاتورة المشتريات النقدية تُدفع كاملة والدفعة غير قابلة للتعديل.
            paidTouched = false;
            paidController.text = invoiceTotal.toString();
          } else if (!paidTouched) {
            final initialPaid = initialInvoice?['paidAmount'];
            paidController.text = initialPaid != null
                ? n(initialPaid).toString()
                : '0';
          }
          final editingExistingInvoice = initialInvoice != null;
          final previousBalanceValue = sale &&
                  !editingExistingInvoice &&
                  payment == 'آجل' &&
                  selectedParty != 'زبون نقدي'
              ? partyBalance(selectedParty ?? '', 'in')
              : 0.0;
          final totalDueValue = netInvoiceTotal + previousBalanceValue;
          final paidValue = n(
            paidController.text,
          ).clamp(0.0, editingExistingInvoice ? netInvoiceTotal : totalDueValue).toDouble();
          final remainingValue = (totalDueValue - paidValue)
              .clamp(0.0, double.infinity)
              .toDouble();

          InputDecoration fieldDecoration(String label, {Widget? prefix}) =>
              InputDecoration(
                prefixIcon: prefix,
                isDense: true,
                filled: true,
                fillColor: Colors.white,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 13,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: gold.withValues(alpha: .55)),
                ),
              );

          Widget labeledField(String label, Widget child) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 10.5,
                  height: 1.1,
                  fontWeight: FontWeight.w600,
                  color: ink,
                ),
              ),
              const SizedBox(height: 7),
              child,
            ],
          );

          Widget pageHeader() => Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(14, 13, 14, 12),
            decoration: const BoxDecoration(
              color: ink,
              borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.receipt_long_outlined,
                      color: gold,
                      size: 25,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        initialInvoice == null
                            ? (sale ? 'فاتورة مبيعات' : 'فاتورة مشتريات')
                            : (sale
                                  ? 'تعديل فاتورة مبيعات'
                                  : 'تعديل فاتورة مشتريات'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 19,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Text(
                      '${pageIndex + 1} / 2',
                      style: const TextStyle(
                        color: gold,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    'رقم الفاتورة: $displayedInvoiceNumber',
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ),
                const SizedBox(height: 9),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: pageIndex == 0 ? .5 : 1,
                    minHeight: 5,
                    backgroundColor: Colors.white24,
                    valueColor: const AlwaysStoppedAnimation<Color>(gold),
                  ),
                ),
              ],
            ),
          );

          Widget detailsPage() => SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: cream,
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: gold.withValues(alpha: .55)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.person_outline, color: gold),
                      const SizedBox(width: 7),
                      Text(
                        'بيانات ${sale ? 'العميل' : 'المورد'} والفاتورة',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: ink,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: labeledField(
                          sale ? 'العميل' : 'المورد',
                          searchableDropdownField(
                            value: parties.contains(selectedParty)
                                ? selectedParty
                                : defaultParty,
                            options: parties,
                            decoration: fieldDecoration(
                              '',
                              prefix: const Icon(
                                Icons.person_outline,
                                color: gold,
                              ),
                            ),
                            hint: parties.isEmpty
                                ? 'لا توجد أسماء مسجلة'
                                : 'اختر ${sale ? 'العميل' : 'المورد'}',
                            onChanged: (value) => refresh(() {
                              selectedParty = value;
                              partyController.text = value ?? '';
                              if (sale && value == 'زبون نقدي') {
                                payment = 'نقدي';
                                paidTouched = false;
                                paidController.text = netInvoiceTotal.toString();
                              }
                            }),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: IconButton.filledTonal(
                          tooltip: sale ? 'إضافة عميل جديد' : 'إضافة مورد جديد',
                          onPressed: () async {
                            final key = sale ? 'customers' : 'suppliers';
                            final added = await createPartyInline(
                              key,
                              sale ? 'إضافة عميل جديد' : 'إضافة مورد جديد',
                            );
                            if (added == null) return;
                            if (!parties.contains(added)) parties.add(added);
                            refresh(() {
                              selectedParty = added;
                              partyController.text = added;
                            });
                          },
                          icon: const Icon(Icons.add),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  labeledField(
                    'تاريخ الفاتورة',
                    TextField(
                      controller: dateController,
                      decoration: fieldDecoration(
                        '',
                        prefix: const Icon(
                          Icons.calendar_today_outlined,
                          color: gold,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  labeledField(
                    sale ? 'طريقة القبض' : 'طريقة الدفع',
                    searchableDropdownField(
                      value: payment,
                      options: const ['نقدي', 'آجل'],
                      decoration: fieldDecoration(
                        '',
                        prefix: const Icon(
                          Icons.payments_outlined,
                          color: gold,
                        ),
                      ),
                      onChanged: (value) => refresh(() {
                        payment = value ?? 'نقدي';
                        paidTouched = false;
                        paidController.text = payment == 'آجل'
                            ? '0'
                            : (sale ? netInvoiceTotal : invoiceTotal).toString();
                      }),
                    ),
                  ),
                ],
              ),
            ),
          );

          Future<void> pickInvoiceItem() async {
            final searchController = TextEditingController();
            final chosen = await showDialog<String>(
              context: context,
              builder: (pickerContext) => StatefulBuilder(
                builder: (pickerContext, updatePicker) {
                  final query = searchController.text.trim().toLowerCase();
                  final filtered = items
                      .where(
                        (entry) =>
                            invoiceChoice(entry).toLowerCase().contains(query),
                      )
                      .toList();
                  return AlertDialog(
                    title: const Text('ابحث عن الصنف'),
                    content: SizedBox(
                      width: double.maxFinite,
                      height: MediaQuery.sizeOf(pickerContext).height * .58,
                      child: Column(
                        children: [
                          TextField(
                            controller: searchController,
                            autofocus: true,
                            decoration: InputDecoration(
                              hintText: 'اكتب اسم الصنف للبحث...',
                              prefixIcon: const Icon(Icons.search),
                              border: const OutlineInputBorder(),
                            ),
                            onChanged: (_) => updatePicker(() {}),
                          ),
                          const SizedBox(height: 10),
                          Expanded(
                            child: filtered.isEmpty
                                ? const Center(
                                    child: Text('لا توجد أصناف مطابقة'),
                                  )
                                : ListView.separated(
                                    itemCount: filtered.length,
                                    separatorBuilder: (_, __) =>
                                        const Divider(height: 1),
                                    itemBuilder: (context, index) {
                                      final choice = invoiceChoice(
                                        filtered[index],
                                      );
                                      return ListTile(
                                        dense: true,
                                        title: Text(choice),
                                        onTap: () => Navigator.pop(
                                          pickerContext,
                                          choice,
                                        ),
                                      );
                                    },
                                  ),
                          ),
                        ],
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(pickerContext),
                        child: const Text('إلغاء'),
                      ),
                      FilledButton.icon(
                        onPressed: () =>
                            Navigator.pop(pickerContext, '__ADD_NEW_ITEM__'),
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
                'unit': addedRecord['unit'] ?? defaultUnit,
                'minStock': n(addedRecord['minStock']),
              };
              if (!items.any(
                (entry) => invoiceChoice(entry) == invoiceChoice(addedItem),
              ))
                items.add(addedItem);
              final addedChoice = invoiceChoice(addedItem);
              final unitPrice = sale
                  ? defaultSalePrice(addedRecord['name'].toString(), addedType)
                  : defaultPurchasePrice(
                      addedRecord['name'].toString(),
                      addedType,
                    );
              refresh(() {
                selectedChoice = addedChoice;
                selectedUnit = addedItem['unit']?.toString() ?? defaultUnit;
                priceController.text = unitPrice == 0
                    ? ''
                    : unitPrice.toString();
              });
              return;
            }
            final item = itemFromInvoiceChoice(chosen, items);
            if (item == null) return;
            final name = item['name'].toString();
            final type = normalizeType(item['type']);
            final unitPrice = sale
                ? defaultSalePrice(name, type)
                : defaultPurchasePrice(name, type);
            final baseUnit = item['unit']?.toString() ?? defaultUnit;
            refresh(() {
              selectedChoice = chosen;
              selectedUnit = baseUnit;
              priceController.text = unitPrice == 0 ? '' : unitPrice.toString();
            });
          }

          Future<void> playBarcodeSuccessSound() async {
            try {
              await const MethodChannel('business_accounting/barcode_sound')
                  .invokeMethod<void>('playSuccessBeep');
            } catch (_) {
              await SystemSound.play(SystemSoundType.alert);
            }
          }

          void showBarcodeSuccess() {
            unawaited(playBarcodeSuccessSound());
            HapticFeedback.lightImpact();
            refresh(() => scanSuccessFlash = true);
            Future.delayed(const Duration(milliseconds: 420), () {
              if (context.mounted && scannerActive) {
                refresh(() => scanSuccessFlash = false);
              }
            });
          }

          void handleInvoiceBarcode(String code) {
            final matchedRecord = findItemByBarcode(code);
            if (matchedRecord == null) {
              msg('لا يوجد صنف مسجل برقم الصنف: $code');
              return;
            }
            final nextChoice = invoiceChoice(matchedRecord);
            final nextItem = itemFromInvoiceChoice(nextChoice, items);
            if (nextItem == null) {
              msg('الصنف غير متاح للاختيار في هذه الفاتورة');
              return;
            }

            // تكرار قراءة نفس الصنف المحدد يزيد الكمية دون إنشاء سطر جديد.
            if (selectedChoice == nextChoice) {
              refresh(() {
                quantityController.text = (n(quantityController.text) + 1)
                    .toString();
              });
              scannedBarcodeCount++;
              showBarcodeSuccess();
              return;
            }

            // عند الانتقال إلى باركود مختلف، احفظ بيانات الصنف السابق أولاً.
            if (selectedChoice != null) {
              final currentItem = itemFromInvoiceChoice(selectedChoice!, items);
              final currentQuantity = n(quantityController.text);
              final currentPrice = n(priceController.text);
              final currentUnit =
                  selectedUnit ??
                  currentItem?['unit']?.toString() ??
                  defaultUnit;
              final currentFactor = unitFactor(
                currentItem == null
                    ? null
                    : findItem(
                        currentItem['name'].toString(),
                        normalizeType(currentItem['type']),
                      ),
                currentUnit,
              );
              if (currentItem == null ||
                  currentQuantity <= 0 ||
                  currentPrice <= 0 ||
                  currentFactor <= 0) {
                msg('أدخل كمية وسعر صحيحين للصنف السابق قبل مسح التالي');
                return;
              }

              if (sale) {
                final currentName = currentItem['name'].toString();
                final currentType = normalizeType(currentItem['type']);
                final requestedBase = currentQuantity / currentFactor;
                final alreadyAdded = lines
                    .where(
                      (line) =>
                          line['name'] == currentName &&
                          normalizeType(line['type']) == currentType,
                    )
                    .fold<double>(
                      0,
                      (sum, line) =>
                          sum + n(line['baseQuantity'] ?? line['quantity']),
                    );
                final available =
                    stock(currentName, currentType) - alreadyAdded;
                if (requestedBase > available + 0.0000001) {
                  msg(
                    'الكمية المطلوبة من $currentName غير متوفرة. '
                    'المتاح: ${available.toStringAsFixed(3)}',
                  );
                  return;
                }
              }

              final currentName = currentItem['name'].toString();
              final currentType = normalizeType(currentItem['type']);
              final existingIndex = lines.indexWhere(
                (line) =>
                    line['name'] == currentName &&
                    normalizeType(line['type']) == currentType &&
                    (line['unit']?.toString() ?? defaultUnit) == currentUnit &&
                    (n(line['price']) - currentPrice).abs() < 0.0000001,
              );
              if (existingIndex >= 0) {
                final existing = lines[existingIndex];
                final newQuantity = n(existing['quantity']) + currentQuantity;
                final newBaseQuantity =
                    n(existing['baseQuantity'] ?? existing['quantity']) +
                    currentQuantity / currentFactor;
                lines[existingIndex] = {
                  ...existing,
                  'quantity': newQuantity,
                  'baseQuantity': newBaseQuantity,
                  'total': newQuantity * currentPrice,
                };
              } else {
                lines.add({
                  'name': currentItem['name'],
                  'type': currentType,
                  'unit': currentUnit,
                  'baseUnit': currentItem['unit'] ?? defaultUnit,
                  'unitFactor': currentFactor,
                  'quantity': currentQuantity,
                  'baseQuantity': currentQuantity / currentFactor,
                  'price': currentPrice,
                  'total': currentQuantity * currentPrice,
                });
              }
            }

            final nextName = nextItem['name'].toString();
            final nextType = normalizeType(nextItem['type']);
            final nextPrice = sale
                ? defaultSalePrice(nextName, nextType)
                : defaultPurchasePrice(nextName, nextType);
            refresh(() {
              selectedChoice = nextChoice;
              selectedUnit = nextItem['unit']?.toString() ?? defaultUnit;
              quantityController.text = '1';
              priceController.text = nextPrice == 0 ? '' : nextPrice.toString();
            });
            scannedBarcodeCount++;
            showBarcodeSuccess();
          }

          Future<void> scanInvoiceItemsContinuously() async {
            refresh(() {
              scannerActive = true;
              scanSuccessFlash = false;
            });
          }

          Widget invoiceScannerPanel() => Container(
            margin: const EdgeInsets.fromLTRB(10, 8, 10, 2),
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: scanSuccessFlash
                  ? Colors.green.withValues(alpha: .18)
                  : cream,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: scanSuccessFlash ? Colors.green : gold,
                width: scanSuccessFlash ? 2 : 1,
              ),
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: 118,
                    height: 104,
                    child: MobileScanner(
                      controller: invoiceScannerController,
                      onDetect: (capture) {
                        if (capture.barcodes.isEmpty) {
                          // بعض الإطارات لا تحتوي على أي باركود؛ نطلب عدة
                          // إطارات فارغة متتالية قبل تحرير قفل الرمز السابق.
                          emptyInvoiceBarcodeFrames++;
                          if (emptyInvoiceBarcodeFrames >= 3) {
                            latchedInvoiceBarcode = null;
                          }
                          return;
                        }

                        final code = capture.barcodes
                            .firstWhere(
                              (barcode) =>
                                  barcode.rawValue?.trim().isNotEmpty == true,
                              orElse: () => capture.barcodes.first,
                            )
                            .rawValue
                            ?.trim();
                        if (code == null || code.isEmpty) return;

                        emptyInvoiceBarcodeFrames = 0;

                        // لا تعِد إضافة الرمز ما دام مستمراً في مجال الكاميرا.
                        if (latchedInvoiceBarcode == code) return;

                        // رمز جديد أو إعادة ظهور الرمز بعد اختفائه فعلياً.
                        latchedInvoiceBarcode = code;
                        handleInvoiceBarcode(code);
                      },
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            scanSuccessFlash
                                ? Icons.check_circle
                                : Icons.qr_code_scanner,
                            color: scanSuccessFlash ? Colors.green : gold,
                            size: 20,
                          ),
                          const SizedBox(width: 6),
                          const Expanded(
                            child: Text(
                              'المسح المتتابع',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        'الأصناف الممسوحة: $scannedBarcodeCount',
                        style: TextStyle(
                          color: scanSuccessFlash ? Colors.green.shade800 : ink,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'يمكنك تعديل السعر والكمية والكاميرا تعمل.',
                        style: TextStyle(fontSize: 10.5),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () => refresh(() {
                            scannerActive = false;
                            scanSuccessFlash = false;
                          }),
                          icon: const Icon(Icons.close, size: 16),
                          label: const Text('إيقاف الكاميرا'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );

          Widget productsPage() => Column(
            children: [
              if (scannerActive) invoiceScannerPanel(),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: cream,
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(
                            color: gold.withValues(alpha: .65),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              initialInvoice == null
                                  ? 'إضافة صنف إلى الفاتورة'
                                  : 'إضافة أو تعديل أصناف الفاتورة',
                              style: const TextStyle(
                                color: ink,
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 9),
                            // عرض اسم الصنف بعرض كامل، ثم توزيع بقية الحقول بمساحات
                            // كافية حتى لا يُقتطع النص أو قيمة الوحدة على شاشات الهاتف.
                            labeledField(
                              'اسم الصنف',
                              Row(
                                children: [
                                  Expanded(
                                    child: Focus(
                                      focusNode: itemFieldFocusNode,
                                      child: InkWell(
                                        onTap: pickInvoiceItem,
                                        borderRadius: BorderRadius.circular(10),
                                        child: InputDecorator(
                                          decoration: fieldDecoration('')
                                              .copyWith(
                                                suffixIcon: const Icon(
                                                  Icons.search,
                                                  color: Color(0xFFB89550),
                                                ),
                                              ),
                                          child: Text(
                                            selectedChoice ??
                                                'اضغط للبحث واختيار الصنف',
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: selectedChoice == null
                                                  ? Colors.black54
                                                  : const Color(0xFF171717),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  IconButton.filledTonal(
                                    tooltip: 'بدء مسح الأصناف بالتتابع',
                                    onPressed: scanInvoiceItemsContinuously,
                                    icon: const Icon(Icons.qr_code_scanner),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 10),
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final quantityField = labeledField(
                                  'الكمية',
                                  TextField(
                                    controller: quantityController,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    decoration: fieldDecoration(''),
                                    onTap: () {
                                      quantityController.clear();
                                      refresh(() {});
                                    },
                                    onChanged: (_) {
                                      refresh(() {});
                                    },
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                );
                                final unitField = labeledField(
                                  'الوحدة',
                                  searchableDropdownField(
                                    value:
                                        selectedUnits.any(
                                          (u) => u['name'] == activeUnit,
                                        )
                                        ? activeUnit
                                        : (selectedUnits.isNotEmpty
                                              ? selectedUnits.first['name']
                                                    .toString()
                                              : null),
                                    options: selectedUnits
                                        .map((u) => u['name'].toString())
                                        .toList(),
                                    decoration: fieldDecoration(''),
                                    onChanged: (unit) {
                                      if (unit == null || chosenItem == null)
                                        return;
                                      final item = findItem(
                                        chosenItem['name'].toString(),
                                        normalizeType(chosenItem['type']),
                                      );
                                      final factor = unitFactor(item, unit);
                                      final basePrice = sale
                                          ? defaultSalePrice(
                                              chosenItem['name'].toString(),
                                              normalizeType(chosenItem['type']),
                                            )
                                          : defaultPurchasePrice(
                                              chosenItem['name'].toString(),
                                              normalizeType(chosenItem['type']),
                                            );
                                      refresh(() {
                                        selectedUnit = unit;
                                        priceController.text = basePrice == 0
                                            ? ''
                                            : (basePrice / factor).toString();
                                      });
                                    },
                                  ),
                                );
                                final priceField = labeledField(
                                  'سعر الوحدة',
                                  TextField(
                                    controller: priceController,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    decoration: fieldDecoration(''),
                                    onChanged: (_) {
                                      refresh(() {});
                                    },
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                );
                                if (constraints.maxWidth < 360) {
                                  return Column(
                                    children: [
                                      Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Expanded(
                                            flex: 2,
                                            child: quantityField,
                                          ),
                                          const SizedBox(width: 9),
                                          Expanded(flex: 3, child: unitField),
                                        ],
                                      ),
                                      const SizedBox(height: 9),
                                      priceField,
                                    ],
                                  );
                                }
                                return Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(flex: 2, child: quantityField),
                                    const SizedBox(width: 9),
                                    Expanded(flex: 3, child: unitField),
                                    const SizedBox(width: 9),
                                    Expanded(flex: 3, child: priceField),
                                  ],
                                );
                              },
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 11,
                                    ),
                                    decoration: BoxDecoration(
                                      color: gold.withValues(alpha: .12),
                                      borderRadius: BorderRadius.circular(9),
                                    ),
                                    child: Text(
                                      'القيمة: ${money(entryTotal)}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: ink,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                FilledButton.icon(
                                  onPressed: () {
                                    final item = chosenItem;
                                    if (item == null ||
                                        quantity <= 0 ||
                                        price <= 0) {
                                      msg('اختر الصنف وأدخل كمية وسعر صحيحين');
                                      return;
                                    }

                                    // التحقق من المخزون عند إضافة الصنف إلى فاتورة البيع،
                                    // مع احتساب الكميات التي أضيفت مسبقاً إلى الفاتورة نفسها.
                                    if (sale) {
                                      final itemName = item['name'].toString();
                                      final itemType = normalizeType(
                                        item['type'],
                                      );
                                      final requestedBaseQuantity =
                                          quantity / activeFactor;
                                      final alreadyAdded = lines
                                          .where(
                                            (line) =>
                                                line['name'] == itemName &&
                                                normalizeType(line['type']) ==
                                                    itemType,
                                          )
                                          .fold<double>(
                                            0,
                                            (sum, line) =>
                                                sum +
                                                (line.containsKey(
                                                      'baseQuantity',
                                                    )
                                                    ? n(line['baseQuantity'])
                                                    : n(line['quantity'])),
                                          );
                                      final available =
                                          stock(itemName, itemType) -
                                          alreadyAdded;
                                      if (available <= 0.0000001) {
                                        msg(
                                          'المادة غير متوفرة في المخزون: $itemName',
                                        );
                                        return;
                                      }
                                      if (requestedBaseQuantity >
                                          available + 0.0000001) {
                                        msg(
                                          'الكمية المطلوبة من $itemName غير متوفرة. المتاح: ${available.toStringAsFixed(3)}',
                                        );
                                        return;
                                      }
                                    }

                                    refresh(() {
                                      lines.add({
                                        'name': item['name'],
                                        'type': normalizeType(item['type']),
                                        'unit': activeUnit.isEmpty
                                            ? (item['unit'] ?? defaultUnit)
                                            : activeUnit,
                                        'baseUnit': item['unit'] ?? defaultUnit,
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
                                  icon: const Icon(Icons.add),
                                  label: const Text('إضافة للفاتورة'),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: ink,
                                    foregroundColor: gold,
                                    padding: EdgeInsets.symmetric(
                                      horizontal: compact ? 9 : 14,
                                      vertical: 12,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(
                            color: gold.withValues(alpha: .55),
                          ),
                        ),
                        child: Column(
                          children: [
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: ink,
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(12),
                                ),
                              ),
                              child: Text(
                                'الأصناف المضافة (${lines.length})',
                                style: const TextStyle(
                                  color: gold,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            if (lines.isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 8,
                                ),
                                color: gold.withValues(alpha: .10),
                                child: const Row(
                                  children: [
                                    Expanded(
                                      flex: 4,
                                      child: Text(
                                        'الصنف',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      flex: 2,
                                      child: Text(
                                        'الكمية/الوحدة',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 10,
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      flex: 2,
                                      child: Text(
                                        'سعر الوحدة',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 10,
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      flex: 2,
                                      child: Text(
                                        'القيمة',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ),
                                    SizedBox(width: 58),
                                  ],
                                ),
                              ),
                            if (lines.isEmpty)
                              const Padding(
                                padding: EdgeInsets.all(20),
                                child: Text(
                                  'لم تتم إضافة أصناف بعد',
                                  style: TextStyle(color: Colors.black54),
                                ),
                              )
                            else
                              ...List.generate(lines.length, (index) {
                                final line = lines[index];
                                return Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 9,
                                  ),
                                  decoration: BoxDecoration(
                                    border: Border(
                                      bottom: BorderSide(
                                        color: gold.withValues(alpha: .2),
                                      ),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        flex: 4,
                                        child: Text(
                                          line['name'].toString(),
                                          maxLines: 3,
                                          softWrap: true,
                                          overflow: TextOverflow.visible,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        flex: 2,
                                        child: Text(
                                          '${line['quantity']} ${line['unit']}',
                                          maxLines: 2,
                                          softWrap: true,
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(fontSize: 11),
                                        ),
                                      ),
                                      Expanded(
                                        flex: 2,
                                        child: Text(
                                          money(n(line['price'])),
                                          maxLines: 2,
                                          softWrap: true,
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(fontSize: 11),
                                        ),
                                      ),
                                      Expanded(
                                        flex: 2,
                                        child: Text(
                                          money(n(line['total'])),
                                          maxLines: 2,
                                          softWrap: true,
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ),
                                      SizedBox(
                                        width: 58,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IconButton(
                                              padding: EdgeInsets.zero,
                                              constraints: const BoxConstraints(
                                                minWidth: 28,
                                                minHeight: 30,
                                              ),
                                              tooltip:
                                                  'تعديل الكمية والوحدة والسعر',
                                              onPressed: () async {
                                                final line =
                                                    Map<String, dynamic>.from(
                                                      lines[index],
                                                    );
                                                final lineItem = findItem(
                                                  line['name'].toString(),
                                                  normalizeType(line['type']),
                                                );
                                                final availableUnits =
                                                    itemUnits(lineItem);
                                                final unitNames = availableUnits
                                                    .map(
                                                      (u) =>
                                                          u['name'].toString(),
                                                    )
                                                    .toList();
                                                final currentUnit =
                                                    line['unit']?.toString() ??
                                                    line['baseUnit']
                                                        ?.toString() ??
                                                    defaultUnit;
                                                if (!unitNames.contains(
                                                  currentUnit,
                                                ))
                                                  unitNames.add(currentUnit);
                                                final edited = await form(
                                                  title: 'تعديل صنف الفاتورة',
                                                  fields: [
                                                    FormInput(
                                                      'quantity',
                                                      'الكمية',
                                                      initial:
                                                          line['quantity']
                                                              ?.toString() ??
                                                          '',
                                                      numeric: true,
                                                    ),
                                                    FormInput(
                                                      'unit',
                                                      'الوحدة',
                                                      options: unitNames,
                                                      initial: currentUnit,
                                                    ),
                                                    FormInput(
                                                      'price',
                                                      'سعر الوحدة',
                                                      initial:
                                                          line['price']
                                                              ?.toString() ??
                                                          '',
                                                      numeric: true,
                                                    ),
                                                  ],
                                                );
                                                if (edited == null) return;
                                                final newQuantity = n(
                                                  edited['quantity'],
                                                );
                                                final enteredPrice = n(
                                                  edited['price'],
                                                );
                                                final newUnit =
                                                    edited['unit'] ??
                                                    currentUnit;
                                                final oldFactor =
                                                    n(line['unitFactor']) > 0
                                                    ? n(line['unitFactor'])
                                                    : 1.0;
                                                final factor =
                                                    newUnit == currentUnit
                                                    ? oldFactor
                                                    : unitFactor(
                                                        lineItem,
                                                        newUnit,
                                                      );
                                                final oldPrice = n(
                                                  line['price'],
                                                );
                                                final newPrice =
                                                    newUnit != currentUnit &&
                                                        (enteredPrice -
                                                                    oldPrice)
                                                                .abs() <
                                                            0.000001
                                                    ? (oldPrice *
                                                          oldFactor /
                                                          factor)
                                                    : enteredPrice;
                                                if (newQuantity <= 0 ||
                                                    newPrice <= 0 ||
                                                    factor <= 0) {
                                                  msg(
                                                    'تحقق من الكمية والسعر والوحدة',
                                                  );
                                                  return;
                                                }
                                                refresh(() {
                                                  lines[index] = {
                                                    ...line,
                                                    'unit': newUnit,
                                                    'unitFactor': factor,
                                                    'quantity': newQuantity,
                                                    'baseQuantity':
                                                        newQuantity / factor,
                                                    'price': newPrice,
                                                    'total':
                                                        newQuantity * newPrice,
                                                  };
                                                });
                                              },
                                              icon: const Icon(
                                                Icons.edit_outlined,
                                                color: Color(0xFFB89550),
                                                size: 18,
                                              ),
                                            ),
                                            IconButton(
                                              padding: EdgeInsets.zero,
                                              constraints: const BoxConstraints(
                                                minWidth: 28,
                                                minHeight: 30,
                                              ),
                                              tooltip: 'حذف',
                                              onPressed: () => refresh(
                                                () => lines.removeAt(index),
                                              ),
                                              icon: const Icon(
                                                Icons.delete_outline,
                                                color: Colors.red,
                                                size: 18,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: gold.withValues(alpha: .13),
                                borderRadius: const BorderRadius.vertical(
                                  bottom: Radius.circular(12),
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Expanded(
                                    child: Text(
                                      'المجموع الإجمالي',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: ink,
                                        fontSize: 15,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    money(invoiceTotal),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: ink,
                                      fontSize: 17,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (sale) ...[
                              const SizedBox(height: 12),
                              labeledField(
                                'الحسم (مبلغ)',
                                TextField(
                                  controller: discountController,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  decoration: fieldDecoration(''),
                                  onChanged: (_) => refresh(() {}),
                                ),
                              ),
                              const SizedBox(height: 5),
                              Align(
                                alignment: Alignment.centerRight,
                                child: Text(
                                  'الصافي بعد الحسم: ${money(netInvoiceTotal)}',
                                  style: const TextStyle(fontWeight: FontWeight.bold, color: ink),
                                ),
                              ),
                            ],
                            if (sale && payment == 'آجل' && selectedParty != 'زبون نقدي' && initialInvoice == null) ...[
                              const SizedBox(height: 8),
                              Align(
                                alignment: Alignment.centerRight,
                                child: Text('الرصيد السابق: ${money(previousBalanceValue)}',
                                  style: const TextStyle(fontWeight: FontWeight.w600, color: ink)),
                              ),
                              Align(
                                alignment: Alignment.centerRight,
                                child: Text('الإجمالي المستحق: ${money(totalDueValue)}',
                                  style: const TextStyle(fontWeight: FontWeight.bold, color: ink, fontSize: 15)),
                              ),
                            ],
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: labeledField(
                                    'الدفعة',
                                    TextField(
                                      controller: paidController,
                                      readOnly:
                                          payment == 'نقدي' ||
                                          (sale &&
                                              selectedParty == 'زبون نقدي'),
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                            decimal: true,
                                          ),
                                      decoration: fieldDecoration(''),
                                      onChanged: (_) {
                                        paidTouched = true;
                                        refresh(() {});
                                      },
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: labeledField(
                                    'الباقي',
                                    InputDecorator(
                                      decoration: fieldDecoration(''),
                                      child: Text(
                                        money(remainingValue),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Align(
                              alignment: Alignment.centerRight,
                              child: Text(
                                'أدخل المبلغ المقبوض/المدفوع فعلياً. الباقي يُسجل ضمن الديون.',
                                style: TextStyle(
                                  color: Colors.black54,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );

          return Dialog(
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 4,
              vertical: 8,
            ),
            child: SizedBox(
              width: screen.width,
              height: screen.height * .91,
              child: Column(
                children: [
                  pageHeader(),
                  Expanded(
                    child: pageIndex == 0 ? detailsPage() : productsPage(),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
                    child: Row(
                      children: [
                        if (pageIndex == 1) ...[
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => refresh(() => pageIndex = 0),
                              icon: const Icon(Icons.arrow_back),
                              label: const Text('السابق'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: ink,
                                side: const BorderSide(color: gold),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () {
                                if (!sale &&
                                    (selectedParty == null ||
                                        selectedParty!.trim().isEmpty)) {
                                  msg('اختر المورد من القائمة');
                                  refresh(() => pageIndex = 0);
                                  return;
                                }
                                if (dateController.text.trim().isEmpty) {
                                  msg('أدخل تاريخ الفاتورة');
                                  return;
                                }
                                if (lines.isEmpty) {
                                  msg('أضف صنفاً واحداً على الأقل');
                                  return;
                                }
                                final effectiveParty =
                                    (selectedParty ?? '').trim().isEmpty
                                    ? defaultParty
                                    : selectedParty!.trim();
                                final totalNow = lines.fold<double>(
                                  0,
                                  (sum, row) => sum + n(row['total']),
                                );
                                final discountNow = sale ? n(discountController.text) : 0.0;
                                if (discountNow < 0 || discountNow > totalNow + 0.000001) {
                                  msg('الحسم يجب أن يكون بين صفر وإجمالي الفاتورة');
                                  return;
                                }
                                final netTotalNow = totalNow - discountNow;
                                final oldBalanceNow = sale &&
                                        payment == 'آجل' &&
                                        effectiveParty != 'زبون نقدي' &&
                                        initialInvoice == null
                                    ? partyBalance(effectiveParty, 'in')
                                    : 0.0;
                                final dueNow = netTotalNow + oldBalanceNow;
                                final enteredPaidNow =
                                    (sale && effectiveParty == 'زبون نقدي')
                                    ? netTotalNow
                                    : n(paidController.text);
                                if (enteredPaidNow < 0 ||
                                    enteredPaidNow > (initialInvoice == null ? dueNow : netTotalNow) + 0.000001) {
                                  msg('الدفعة يجب أن تكون بين صفر وإجمالي المستحق');
                                  return;
                                }
                                final previousDebtPaidNow = initialInvoice == null
                                    ? enteredPaidNow.clamp(0.0, oldBalanceNow).toDouble()
                                    : 0.0;
                                final invoicePaidNow = initialInvoice == null
                                    ? (enteredPaidNow - previousDebtPaidNow).clamp(0.0, netTotalNow).toDouble()
                                    : enteredPaidNow;
                                final remainingDueNow = initialInvoice == null
                                    ? (dueNow - enteredPaidNow).clamp(0.0, double.infinity).toDouble()
                                    : (netTotalNow - enteredPaidNow).clamp(0.0, double.infinity).toDouble();
                                if (!sale && payment == 'نقدي') {
                                  // عند إنشاء فاتورة جديدة نتحقق من كامل قيمتها.
                                  // عند تعديل فاتورة قائمة نعيد احتساب دفعتها القديمة مؤقتاً،
                                  // حتى يُطلب من الصندوق تغطية الزيادة فقط.
                                  double previousPaid = 0;
                                  if (initialInvoice != null) {
                                    final oldRows =
                                        (initialInvoice['rows'] as List? ??
                                                const [])
                                            .whereType<Map>()
                                            .toList();
                                    final oldTotal = oldRows.fold<double>(
                                      0,
                                      (sum, row) => sum + n(row['total']),
                                    );
                                    final storedPaid =
                                        initialInvoice['paidAmount'];
                                    if (storedPaid != null &&
                                        n(storedPaid) > 0) {
                                      previousPaid = n(storedPaid);
                                    } else if (initialInvoice['payment'] !=
                                        'آجل') {
                                      previousPaid = oldTotal;
                                    }
                                  }
                                  final availableForEdit =
                                      cashBalance + previousPaid;
                                  if (enteredPaidNow > availableForEdit + 0.000001) {
                                    msg(
                                      'رصيد الصندوق غير كافٍ. المتاح بعد احتساب دفعة الفاتورة السابقة: ${money(availableForEdit)}، والمطلوب: ${money(enteredPaidNow)}',
                                    );
                                    refresh(() => pageIndex = 0);
                                    return;
                                  }
                                }
                                Navigator.pop(dialogContext, {
                                  'party': effectiveParty,
                                  'date': dateController.text.trim(),
                                  'payment': remainingDueNow <= 0.000001
                                      ? 'نقدي'
                                      : 'آجل',
                                  'paidAmount': invoicePaidNow,
                                  'totalPaidAmount': enteredPaidNow,
                                  'previousDebtPaidAmount': previousDebtPaidNow,
                                  'previousBalance': oldBalanceNow,
                                  'invoiceBalance': netTotalNow - invoicePaidNow,
                                  'discountAmount': discountNow,
                                  'invoiceTotal': totalNow,
                                  'netTotal': netTotalNow,
                                  'balance': remainingDueNow,
                                  'lines': lines
                                      .map((e) => Map<String, dynamic>.from(e))
                                      .toList(),
                                  'printAfterSave': false,
                                });
                              },
                              icon: const Icon(Icons.save_outlined),
                              label: const Text('حفظ الفاتورة'),
                              style: FilledButton.styleFrom(
                                backgroundColor: ink,
                                foregroundColor: gold,
                              ),
                            ),
                          ),
                          if (sale) ...[
                            const SizedBox(width: 8),
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: () {
                                  if (dateController.text.trim().isEmpty) {
                                    msg('أدخل تاريخ الفاتورة');
                                    return;
                                  }
                                  if (lines.isEmpty) {
                                    msg('أضف صنفاً واحداً على الأقل');
                                    return;
                                  }
                                  final effectiveParty =
                                      (selectedParty ?? '').trim().isEmpty
                                      ? defaultParty
                                      : selectedParty!.trim();
                                  final totalNow = lines.fold<double>(
                                    0,
                                    (sum, row) => sum + n(row['total']),
                                  );
                                  final discountNow = n(discountController.text);
                                  if (discountNow < 0 || discountNow > totalNow + 0.000001) {
                                    msg('الحسم يجب أن يكون بين صفر وإجمالي الفاتورة');
                                    return;
                                  }
                                  final netTotalNow = totalNow - discountNow;
                                  final oldBalanceNow = payment == 'آجل' &&
                                          effectiveParty != 'زبون نقدي' &&
                                          initialInvoice == null
                                      ? partyBalance(effectiveParty, 'in')
                                      : 0.0;
                                  final dueNow = netTotalNow + oldBalanceNow;
                                  final enteredPaidNow =
                                      effectiveParty == 'زبون نقدي'
                                      ? netTotalNow
                                      : n(paidController.text);
                                  if (enteredPaidNow < 0 ||
                                      enteredPaidNow > (initialInvoice == null ? dueNow : netTotalNow) + 0.000001) {
                                    msg('الدفعة يجب أن تكون بين صفر وإجمالي المستحق');
                                    return;
                                  }
                                  final previousDebtPaidNow = initialInvoice == null
                                      ? enteredPaidNow.clamp(0.0, oldBalanceNow).toDouble()
                                      : 0.0;
                                  final invoicePaidNow = initialInvoice == null
                                      ? (enteredPaidNow - previousDebtPaidNow).clamp(0.0, netTotalNow).toDouble()
                                      : enteredPaidNow;
                                  final remainingDueNow = initialInvoice == null
                                      ? (dueNow - enteredPaidNow).clamp(0.0, double.infinity).toDouble()
                                      : (netTotalNow - enteredPaidNow).clamp(0.0, double.infinity).toDouble();
                                  Navigator.pop(dialogContext, {
                                    'party': effectiveParty,
                                    'date': dateController.text.trim(),
                                    'payment': remainingDueNow <= 0.000001
                                        ? 'نقدي'
                                        : 'آجل',
                                    'paidAmount': invoicePaidNow,
                                    'totalPaidAmount': enteredPaidNow,
                                    'previousDebtPaidAmount': previousDebtPaidNow,
                                    'previousBalance': oldBalanceNow,
                                    'invoiceBalance': netTotalNow - invoicePaidNow,
                                    'discountAmount': discountNow,
                                    'invoiceTotal': totalNow,
                                    'netTotal': netTotalNow,
                                    'balance': remainingDueNow,
                                    'lines': lines
                                        .map(
                                          (e) => Map<String, dynamic>.from(e),
                                        )
                                        .toList(),
                                    'printAfterSave': true,
                                  });
                                },
                                icon: const Icon(Icons.print),
                                label: const Text('طباعة وحفظ'),
                                style: FilledButton.styleFrom(
                                  backgroundColor: gold,
                                  foregroundColor: ink,
                                ),
                              ),
                            ),
                          ],
                        ] else ...[
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.pop(dialogContext),
                              child: const Text('إلغاء'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: ink,
                                side: const BorderSide(color: gold),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () {
                                if (!sale &&
                                    (selectedParty == null ||
                                        selectedParty!.trim().isEmpty)) {
                                  msg('اختر المورد من القائمة');
                                  return;
                                }
                                if (dateController.text.trim().isEmpty) {
                                  msg('أدخل تاريخ الفاتورة');
                                  return;
                                }
                                refresh(() => pageIndex = 1);
                              },
                              icon: const Icon(Icons.arrow_forward),
                              label: const Text('التالي: الأصناف'),
                              style: FilledButton.styleFrom(
                                backgroundColor: ink,
                                foregroundColor: gold,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    await invoiceScannerController.dispose();
    partyController.dispose();
    dateController.dispose();
    quantityController.dispose();
    itemFieldFocusNode.dispose();
    priceController.dispose();
    paidController.dispose();
    discountController.dispose();
    return result;
  }

  Future<void> addPurchase() async {
    if (!hasPagePermission(1)) {
      msg('ليس لديك صلاحية لتنفيذ هذه العملية');
      return;
    }
    final items = availableItemsForInvoice(sale: false);
    if (items.isEmpty) {
      msg('أضف الأصناف من صفحة الأصناف أولاً');
      return;
    }

    final invoice = await invoiceEditor(items: items, sale: false);
    if (invoice == null) return;
    final header = invoice;
    final cashPaid = n(header['paidAmount']);
    if (cashPaid > 0 && !ensureCashAvailable(cashPaid)) return;
    final linesFromDialog = (invoice['lines'] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final lines = linesFromDialog;
    if (lines.isEmpty) return;

    final invoiceNumber = nextInvoiceNumber('purchases');
    final invoiceId = newInvoiceId('PUR');
    final createdAt = DateTime.now().toIso8601String();
    final invoiceTotal = lines.fold<double>(
      0,
      (sum, row) => sum + n(row['total']),
    );
    final party = (header['party'] ?? '').trim().isEmpty
        ? 'مورد عام'
        : header['party']!.trim();

    final invoiceRows = lines
        .map(
          (line) => <String, dynamic>{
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
            'createdBy': authenticatedUsername.value.isEmpty
                ? 'غير معروف'
                : authenticatedUsername.value,
            'createdByRole': authenticatedRole.value,
          },
        )
        .toList();
    setState(() {
      data['purchases']!.addAll(invoiceRows);
      _appendAudit(
        'إنشاء فاتورة',
        'purchases',
        recordId: invoiceId,
        details: {
          'invoiceNumber': invoiceNumber,
          'rows': invoiceRows.length,
          'total': invoiceTotal,
        },
      );
    });
    await _queueSyncOperation(
      action: 'upsert',
      section: 'purchases',
      recordId: invoiceId,
      payload: {
        'invoiceId': invoiceId,
        'invoiceNumber': invoiceNumber,
        'rows': invoiceRows,
      },
    );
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
    if (!hasPagePermission(6)) {
      msg('ليس لديك صلاحية لتنفيذ هذه العملية');
      return;
    }
    if (!await _trialAllows('المبيعات')) return;
    final items = availableItemsForInvoice(sale: true);
    if (items.isEmpty) {
      msg('لا توجد أصناف متاحة للبيع');
      return;
    }

    final invoice = await invoiceEditor(items: items, sale: true);
    if (invoice == null) return;
    final header = invoice;
    final lines = (invoice['lines'] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final soldTotals = <String, double>{};
    for (final line in lines) {
      final key = '${line['name']}|${line['type']}';
      soldTotals[key] =
          (soldTotals[key] ?? 0) +
          (line.containsKey('baseQuantity')
              ? n(line['baseQuantity'])
              : n(line['quantity']));
    }
    for (final entry in soldTotals.entries) {
      final parts = entry.key.split('|');
      final available = stock(parts[0], parts[1]);
      if (entry.value > available + 0.0000001) {
        msg(
          'الكمية غير كافية من ${parts[0]}. المتوفر: ${available.toStringAsFixed(2)}',
        );
        return;
      }
    }
    if (lines.isEmpty) return;

    final invoiceNumber = nextInvoiceNumber('sales');
    final invoiceId = newInvoiceId('SAL');
    final createdAt = DateTime.now().toIso8601String();
    final invoiceTotal = lines.fold<double>(
      0,
      (sum, row) => sum + n(row['total']),
    );
    final discountAmount = n(header['discountAmount']).clamp(0.0, invoiceTotal).toDouble();
    final netInvoiceTotal = invoiceTotal - discountAmount;
    final party = (header['party'] ?? '').trim().isEmpty
        ? 'زبون نقدي'
        : header['party']!.trim();
    final previousBalance = party == 'زبون نقدي'
        ? 0.0
        : n(header['previousBalance'] ??
            (header['payment'] == 'آجل' ? partyBalance(party, 'in') : 0.0));

    final invoiceRows = lines
        .map(
          (line) => <String, dynamic>{
            ...line,
            'payment': header['payment'],
            'paidAmount': n(header['paidAmount']),
            'totalPaidAmount': n(header['totalPaidAmount'] ?? header['paidAmount']),
            'previousDebtPaidAmount': n(header['previousDebtPaidAmount']),
            'invoiceBalance': n(header['invoiceBalance'] ?? header['balance']),
            'balance': n(header['balance']),
            'discountAmount': discountAmount,
            'netTotal': netInvoiceTotal,
            'previousBalance': previousBalance,
            'party': party,
            'date': header['date'],
            'createdAt': createdAt,
            'invoiceId': invoiceId,
            'invoiceNumber': invoiceNumber,
            'invoiceTotal': invoiceTotal,
            'createdBy': authenticatedUsername.value.isEmpty
                ? 'غير معروف'
                : authenticatedUsername.value,
            'createdByRole': authenticatedRole.value,
          },
        )
        .toList();
    setState(() {
      data['sales']!.addAll(invoiceRows);
      _appendAudit(
        'إنشاء فاتورة',
        'sales',
        recordId: invoiceId,
        details: {
          'invoiceNumber': invoiceNumber,
          'rows': invoiceRows.length,
          'total': invoiceTotal,
        },
      );
    });
    await _queueSyncOperation(
      action: 'upsert',
      section: 'sales',
      recordId: invoiceId,
      payload: {
        'invoiceId': invoiceId,
        'invoiceNumber': invoiceNumber,
        'rows': invoiceRows,
      },
    );
    await saveData();

    final previousDebtPaymentAmount = n(header['previousDebtPaidAmount']);
    if (previousDebtPaymentAmount > 0.000001 && party != 'زبون نقدي') {
      var amountToApply = previousDebtPaymentAmount;
      final previousDebts = data['debts']!
          .where((debt) =>
              debt['direction'] == 'in' &&
              debt['party'] == party &&
              n(debt['remaining']) > 0.000001)
          .toList()
        ..sort((a, b) => (rowDate(a) ?? DateTime(2100))
            .compareTo(rowDate(b) ?? DateTime(2100)));
      final debtsBefore = previousDebts
          .map((debt) => Map<String, dynamic>.from(debt))
          .toList();
      for (final debt in previousDebts) {
        if (amountToApply <= 0.000001) break;
        final oldRemaining = n(debt['remaining']);
        final applied = oldRemaining < amountToApply ? oldRemaining : amountToApply;
        debt['remaining'] = oldRemaining - applied;
        amountToApply -= applied;
      }
      final paymentId = 'payment-${DateTime.now().microsecondsSinceEpoch}';
      final paymentRecord = <String, dynamic>{
        'id': paymentId,
        'direction': 'in',
        'party': party,
        'amount': previousDebtPaymentAmount,
        'date': header['date'],
        'note': 'تحصيل رصيد سابق مع فاتورة المبيعات رقم $invoiceNumber',
        'invoiceId': invoiceId,
        'createdBy': _auditActor(),
        'createdByRole': authenticatedRole.value,
      };
      setState(() {
        data['debtPayments']!.add(paymentRecord);
        _appendAudit(
          'تسديد دين',
          'debtPayments',
          recordId: paymentId,
          details: {
            'party': party,
            'direction': 'in',
            'amount': previousDebtPaymentAmount,
            'sourceInvoiceId': invoiceId,
            'debtsBefore': debtsBefore,
            'debtsAfter': previousDebts
                .map((debt) => Map<String, dynamic>.from(debt))
                .toList(),
          },
        );
      });
      await _queueSyncOperation(
        action: 'upsert',
        section: 'debtPayments',
        recordId: paymentId,
        payload: paymentRecord,
      );
      for (final debt in previousDebts) {
        await _queueSyncOperation(
          action: 'upsert',
          section: 'debts',
          recordId: debt['id']?.toString() ??
              'debt:${debt['direction']}:${debt['party']}:${debt['date']}',
          payload: Map<String, dynamic>.from(debt),
        );
      }
      await saveData();
    }

    final currentInvoiceBalance = n(
      header['invoiceBalance'] ?? header['balance'],
    );
    if (currentInvoiceBalance > 0.000001 && party != 'زبون نقدي') {
      await addRecord('debts', {
        'direction': 'in',
        'party': party,
        'amount': netInvoiceTotal,
        'remaining': currentInvoiceBalance,
        'invoiceId': invoiceId,
        'invoiceNumber': invoiceNumber,
        'note': 'فاتورة مبيعات رقم $invoiceNumber',
        'date': header['date'],
      });
    }

    msg('تم تسجيل فاتورة المبيعات رقم $invoiceNumber');

    // الطباعة تتم بعد حفظ الفاتورة وتسجيل حركاتها، ولا تعيد إنشاء أي حركة.
    if (header['printAfterSave'] == true) {
      final savedInvoice = {
        'invoiceId': invoiceId,
        'invoiceNumber': invoiceNumber,
        'party': party,
        'date': header['date'],
        'createdAt': createdAt,
        'payment': header['payment'],
        'paidAmount': n(header['paidAmount']),
        'totalPaidAmount': n(header['totalPaidAmount'] ?? header['paidAmount']),
        'previousDebtPaidAmount': n(header['previousDebtPaidAmount']),
        'invoiceBalance': n(header['invoiceBalance'] ?? header['balance']),
        'balance': n(header['balance']),
        'discountAmount': discountAmount,
        'netTotal': netInvoiceTotal,
        'invoiceTotal': invoiceTotal,
        'previousBalance': previousBalance,
        'rows': invoiceRows,
      };
      if (settings['invoicePrintMethod'] == 'thermal') {
        await printSalesInvoiceDirect(savedInvoice);
      } else {
        await printSalesInvoiceAndroid(savedInvoice);
      }
    }
  }

  // إدارة الصنف هنا عامة ولا تتضمن وصفات أو عمليات إنتاج.

  // ---------------- المصاريف ----------------

  // ---------------- سندات الصرف من المستودع ----------------

  Future<void> addStockIssue() async {
    if (!hasPagePermission(17)) {
      msg('ليس لديك صلاحية لتنفيذ هذه العملية');
      return;
    }
    final candidates = stockItems
        .where(
          (item) =>
              stock(item['name'].toString(), normalizeType(item['type'])) >
              0.000001,
        )
        .toList();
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
        FormInput(
          'reason',
          'نوع الحركة',
          options: ['صرف تشغيلي', 'هدر/تالف'],
          initial: 'صرف تشغيلي',
        ),
        FormInput('quantity', 'الكمية المصروفة', numeric: true),
        FormInput(
          'unit',
          'وحدة الصرف',
          options: availableUnits.map((u) => u['name'].toString()).toList(),
          initial: item['unit']?.toString() ?? defaultUnit,
        ),
        FormInput('note', 'بيان الصرف أو سبب الهدر', required: false),
        FormInput('date', 'تاريخ الصرف', initial: today(), isDate: true),
      ],
    );
    if (selected == null) return;
    final unit =
        selected['unit']?.toString() ?? item['unit']?.toString() ?? defaultUnit;
    final quantity = n(selected['quantity']);
    final conversion = unitFactor(definition, unit);
    final baseQuantity = quantity / (conversion > 0 ? conversion : 1);
    if (quantity <= 0) {
      msg('أدخل كمية صرف صحيحة');
      return;
    }
    final available = stock(name, type);
    if (baseQuantity > available + 0.000001) {
      msg(
        'الرصيد غير كافٍ من $name. المتوفر: ${available.toStringAsFixed(2)} ${item['unit']}',
      );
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
        'name':
            '${selected['reason'] == 'هدر/تالف' ? 'هدر/تالف' : 'استهلاك مخزني'} - $name',
        'amount': totalCost,
        'payment': 'داخلي',
        'supplier': '',
        'note': 'سند صرف مخزني: ${selected['note'] ?? ''}',
        'date': selected['date'] ?? today(),
        'isStockIssue': true,
      });
      _appendAudit(
        'إضافة',
        'stockIssues',
        recordId: issueId,
        details: {'name': name, 'quantity': quantity, 'totalCost': totalCost},
      );
    });
    await _queueSyncOperation(
      action: 'upsert',
      section: 'stockIssues',
      recordId: issueId,
      payload: issue,
    );
    final linkedIssueExpense = data['expenses']!.last;
    await _queueSyncOperation(
      action: 'upsert',
      section: 'expenses',
      recordId: issueId,
      payload: Map<String, dynamic>.from(linkedIssueExpense),
    );
    await saveData();
    msg('تم تسجيل صرف $quantity $unit من $name بقيمة ${money(totalCost)}');
  }

  Future<void> deleteStockIssue(Map<String, dynamic> issue) async {
    if (!hasPagePermission(17)) {
      msg('ليس لديك صلاحية لتنفيذ هذه العملية');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف سند الصرف'),
        content: Text(
          'سيُعاد ${n(issue['quantity']).toStringAsFixed(2)} ${issue['unit'] ?? ''} إلى مخزون ${issue['name']}، وسيُحذف قيد المصروف المرتبط. هل تريد المتابعة؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final id = issue['issueId']?.toString();
    final removedIssue = Map<String, dynamic>.from(issue);
    final removedExpenses = data['expenses']!
        .where(
          (e) => e['isStockIssue'] == true && e['expenseId']?.toString() == id,
        )
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    setState(() {
      data['stockIssues']!.remove(issue);
      data['expenses']!.removeWhere(
        (e) => e['isStockIssue'] == true && e['expenseId']?.toString() == id,
      );
      _appendAudit(
        'حذف',
        'stockIssues',
        recordId: id,
        details: {'deletedRecord': removedIssue},
      );
    });
    await _queueSyncOperation(
      action: 'delete',
      section: 'stockIssues',
      recordId: id ?? 'stock-issue',
      payload: {'deletedRecord': removedIssue},
    );
    for (final row in removedExpenses) {
      await _queueSyncOperation(
        action: 'delete',
        section: 'expenses',
        recordId: row['expenseId']?.toString() ?? id ?? 'stock-expense',
        payload: {'deletedRecord': row},
      );
    }
    await saveData();
    msg('تم حذف سند الصرف وإعادة الكمية إلى المخزون');
  }

  Widget stockIssuesPage() {
    final rows = data['stockIssues']!
        .where((row) => _isWithinListRange('stockIssues', row))
        .toList()
        .reversed
        .toList();
    return Column(
      children: [
        heading(
          'سندات الصرف',
          'صرف أي مادة من المستودع مع تسجيل تكلفتها كمصروف تشغيل غير نقدي',
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: addStockIssue,
              icon: const Icon(Icons.outbox),
              label: const Text('إنشاء سند صرف'),
            ),
          ),
        ),
        _listDateRangeBar('stockIssues'),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Text(
                    data['stockIssues']!.isEmpty
                        ? 'لا توجد سندات صرف حتى الآن'
                        : 'لا توجد سندات صرف ضمن الفترة المحددة',
                  ),
                )
              : ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (ctx, index) {
                    final row = rows[index];
                    return Card(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      child: ListTile(
                        title: Text(row['name']?.toString() ?? ''),
                        subtitle: Text(
                          '${row['reason'] ?? 'صرف تشغيلي'} • ${n(row['quantity']).toStringAsFixed(2)} ${row['unit'] ?? ''} • ${row['date'] ?? ''}\n${row['note'] ?? ''}',
                        ),
                        isThreeLine: true,
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              money(n(row['totalCost'])),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            IconButton(
                              tooltip: 'حذف السند',
                              onPressed: () => deleteStockIssue(row),
                              icon: const Icon(
                                Icons.delete_outline,
                                color: Colors.red,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> addExpense() async {
    if (!hasPagePermission(7)) {
      msg('ليس لديك صلاحية لتنفيذ هذه العملية');
      return;
    }
    final supplierNames = (data['suppliers'] ?? <Map<String, dynamic>>[])
        .map((e) => e['name']?.toString() ?? '')
        .where((name) => name.trim().isNotEmpty)
        .toSet()
        .toList();
    final v = await form(
      title: 'إضافة مصروف',
      fields: [
        FormInput('name', 'تصنيف المصروف'),
        FormInput('amount', 'المبلغ', numeric: true),
        FormInput(
          'payment',
          'طريقة الدفع',
          options: const ['نقدي', 'آجل'],
          initial: 'نقدي',
        ),
        FormInput(
          'supplier',
          'الجهة المستحقة (المورد)',
          options: supplierNames,
          required: false,
          visibleWhenKey: 'payment',
          visibleWhenValue: 'آجل',
          onAdd: () => createPartyInline('suppliers', 'إضافة مورد جديد'),
        ),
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
    if (!hasPagePermission(7)) {
      msg('ليس لديك صلاحية لتنفيذ هذه العملية');
      return;
    }
    final oldCategory = expense['name']?.toString() ?? '';
    final suppliers = (data['suppliers'] ?? <Map<String, dynamic>>[])
        .map((e) => e['name']?.toString() ?? '')
        .where((e) => e.trim().isNotEmpty)
        .toSet()
        .toList();
    final currentSupplier = expense['supplier']?.toString() ?? '';
    if (currentSupplier.isNotEmpty && !suppliers.contains(currentSupplier))
      suppliers.insert(0, currentSupplier);
    final oldId = expense['expenseId']?.toString() ?? '';
    Map<String, dynamic>? linkedDebt;
    if (oldId.isNotEmpty) {
      for (final debt in data['debts']!) {
        if (debt['expenseId']?.toString() == oldId) {
          linkedDebt = debt;
          break;
        }
      }
    }
    final debtToUpdate = linkedDebt;
    final paid = debtToUpdate == null
        ? 0.0
        : n(debtToUpdate['amount']) - n(debtToUpdate['remaining']);
    final v = await form(
      title: 'تعديل المصروف',
      fields: [
        FormInput('name', 'تصنيف المصروف', initial: oldCategory),
        FormInput(
          'amount',
          'المبلغ',
          numeric: true,
          initial: n(expense['amount']).toString(),
        ),
        FormInput(
          'payment',
          'طريقة الدفع',
          options: const ['نقدي', 'آجل'],
          initial: expense['payment']?.toString() ?? 'نقدي',
        ),
        FormInput(
          'supplier',
          'الجهة المستحقة (المورد)',
          options: suppliers,
          initial: expense['supplier']?.toString() ?? '',
          required: false,
          visibleWhenKey: 'payment',
          visibleWhenValue: 'آجل',
          onAdd: () => createPartyInline('suppliers', 'إضافة مورد جديد'),
        ),
        FormInput(
          'note',
          'ملاحظات',
          initial: expense['note']?.toString() ?? '',
          required: false,
        ),
        FormInput(
          'date',
          'تاريخ المصروف',
          initial: expense['date']?.toString() ?? today(),
          isDate: true,
        ),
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
    if (deferred && supplier.isEmpty) {
      msg('اختر المورد المستحق للمصروف الآجل');
      return;
    }
    if (debtToUpdate != null &&
        paid > 0.000001 &&
        (!deferred || supplier != debtToUpdate['party'])) {
      msg('لا يمكن تغيير طريقة الدفع أو المورد بعد تسديد جزء من الدين');
      return;
    }
    if (!deferred) {
      final oldCashExpense = expense['payment'] == 'آجل'
          ? 0.0
          : n(expense['amount']);
      if (!ensureCashAvailable(amount, available: cashBalance + oldCashExpense))
        return;
    }
    final expenseBefore = Map<String, dynamic>.from(expense);
    final linkedDebtBefore = debtToUpdate == null
        ? null
        : Map<String, dynamic>.from(debtToUpdate);
    Map<String, dynamic>? linkedDebtAfter;
    Map<String, dynamic>? deletedLinkedDebt;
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
          final newLinkedDebt = <String, dynamic>{
            'direction': 'out',
            'party': supplier,
            'amount': amount,
            'remaining': amount,
            'expenseId': oldId.isNotEmpty ? oldId : newInvoiceId('EXP'),
            'note': 'مصروف آجل: ${v['name']}',
            'date': v['date'],
            'createdBy': _auditActor(),
            'createdByRole': authenticatedRole.value,
          };
          data['debts']!.add(newLinkedDebt);
          expense['expenseId'] ??= newLinkedDebt['expenseId'];
          linkedDebtAfter = Map<String, dynamic>.from(newLinkedDebt);
          _appendAudit(
            'إنشاء دين مرتبط بمصروف',
            'debts',
            recordId: newLinkedDebt['expenseId']?.toString(),
            details: {
              'after': linkedDebtAfter,
              'expenseId': expense['expenseId'],
            },
          );
        }
        if (debtToUpdate != null) {
          linkedDebtAfter = Map<String, dynamic>.from(debtToUpdate);
          _appendAudit(
            'تعديل دين مرتبط بمصروف',
            'debts',
            recordId:
                debtToUpdate['id']?.toString() ??
                debtToUpdate['expenseId']?.toString(),
            details: {'before': linkedDebtBefore, 'after': linkedDebtAfter},
          );
        }
      } else if (debtToUpdate != null) {
        deletedLinkedDebt = Map<String, dynamic>.from(debtToUpdate);
        data['debts']!.remove(debtToUpdate);
        _appendAudit(
          'حذف دين مرتبط بمصروف',
          'debts',
          recordId:
              debtToUpdate['id']?.toString() ??
              debtToUpdate['expenseId']?.toString(),
          details: {
            'deletedRecord': deletedLinkedDebt,
            'before': linkedDebtBefore,
          },
        );
      }
      _appendAudit(
        'تعديل',
        'expenses',
        recordId: expense['expenseId']?.toString(),
        details: {
          'before': expenseBefore,
          'after': Map<String, dynamic>.from(expense),
        },
      );
    });
    await _queueSyncOperation(
      action: 'upsert',
      section: 'expenses',
      recordId:
          expense['expenseId']?.toString() ??
          "expense-${expense['date']}-${expense['amount']}",
      payload: Map<String, dynamic>.from(expense),
    );
    if (deferred) {
      Map<String, dynamic>? currentLinkedDebt = debtToUpdate;
      if (currentLinkedDebt == null) {
        for (final candidate in data['debts']!) {
          if (candidate['expenseId']?.toString() ==
              expense['expenseId']?.toString()) {
            currentLinkedDebt = candidate;
            break;
          }
        }
      }
      if (currentLinkedDebt != null) {
        await _queueSyncOperation(
          action: 'upsert',
          section: 'debts',
          recordId:
              currentLinkedDebt['id']?.toString() ??
              currentLinkedDebt['expenseId']?.toString() ??
              oldId,
          payload: Map<String, dynamic>.from(currentLinkedDebt),
        );
      }
    } else if (debtToUpdate != null) {
      await _queueSyncOperation(
        action: 'delete',
        section: 'debts',
        recordId: debtToUpdate['id']?.toString() ?? oldId,
        payload: {'deletedRecord': Map<String, dynamic>.from(debtToUpdate)},
      );
    }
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
    if (name.isEmpty) {
      msg('أدخل الاسم');
      return null;
    }
    if (data[key]!.any((e) => e['name'] == name)) {
      msg('الاسم موجود مسبقاً');
      return null;
    }
    await addRecord(key, {...v, 'name': name, 'date': today()});
    return name;
  }

  Future<void> addParty(String key, String title) async {
    final requiredPage = key == 'customers' ? 12 : 13;
    if (!hasPagePermission(requiredPage)) {
      msg('ليس لديك صلاحية لتنفيذ هذه العملية');
      return;
    }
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
    final requiredPage = key == 'customers' ? 12 : 13;
    if (!hasPagePermission(requiredPage)) {
      msg('ليس لديك صلاحية لتنفيذ هذه العملية');
      return;
    }
    final v = await form(
      title: 'تعديل البيانات',
      fields: [
        FormInput('name', 'الاسم', initial: row['name']?.toString() ?? ''),
        FormInput(
          'phone',
          'الهاتف',
          initial: row['phone']?.toString() ?? '',
          required: false,
        ),
        FormInput(
          'address',
          'العنوان',
          initial: row['address']?.toString() ?? '',
          required: false,
        ),
      ],
    );
    if (v == null) return;
    final oldName = row['name']?.toString() ?? '';
    final newName = (v['name'] ?? '').trim();
    if (newName.isEmpty) {
      msg('أدخل الاسم');
      return;
    }
    if (data[key]!.any((e) => !identical(e, row) && e['name'] == newName)) {
      msg('الاسم موجود مسبقاً');
      return;
    }
    final partyBefore = Map<String, dynamic>.from(row);
    var changedRelatedRecords = 0;
    setState(() {
      row['name'] = newName;
      row['phone'] = v['phone'];
      row['address'] = v['address'];
      final relatedKeys = key == 'customers'
          ? <String>['sales', 'debts', 'debtPayments']
          : <String>['purchases', 'debts', 'debtPayments'];
      for (final relatedKey in relatedKeys) {
        for (final record in data[relatedKey]!) {
          if (record['party'] == oldName) {
            record['party'] = newName;
            changedRelatedRecords++;
          }
        }
      }
      _appendAudit(
        'تعديل',
        key,
        recordId: row['id']?.toString(),
        details: {
          'before': partyBefore,
          'after': Map<String, dynamic>.from(row),
          'oldName': oldName,
          'newName': newName,
          'changedRelatedRecords': changedRelatedRecords,
        },
      );
    });
    await _queueSyncOperation(
      action: 'upsert',
      section: key,
      recordId: row['id']?.toString() ?? '$key:$newName',
      payload: Map<String, dynamic>.from(row),
    );
    final relatedKeys = key == 'customers'
        ? <String>['sales', 'debts', 'debtPayments']
        : <String>['purchases', 'debts', 'debtPayments'];
    for (final relatedKey in relatedKeys) {
      for (final relatedRecord in data[relatedKey]!) {
        if (relatedRecord['party'] == newName) {
          final relatedId =
              relatedRecord['id']?.toString() ??
              relatedRecord['invoiceId']?.toString() ??
              relatedRecord['expenseId']?.toString() ??
              '$relatedKey:$newName:${relatedRecord['date']}';
          await _queueSyncOperation(
            action: 'upsert',
            section: relatedKey,
            recordId: relatedId,
            payload: Map<String, dynamic>.from(relatedRecord),
          );
        }
      }
    }
    await saveData();
    msg('تم تعديل بيانات $oldName');
  }

  Future<void> removeParty(String key, Map<String, dynamic> row) async {
    final requiredPage = key == 'customers' ? 12 : 13;
    if (!hasPagePermission(requiredPage)) {
      msg('ليس لديك صلاحية لتنفيذ هذه العملية');
      return;
    }
    final name = row['name']?.toString() ?? '';
    final isCustomer = key == 'customers';
    final linkedInvoices = (data[isCustomer ? 'sales' : 'purchases'] ?? []).any(
      (entry) => entry['party'] == name,
    );
    final linkedDebts =
        data['debts']!.any((entry) => entry['party'] == name) ||
        data['debtPayments']!.any((entry) => entry['party'] == name);
    if (linkedInvoices || linkedDebts) {
      msg(
        'لا يمكن حذف هذا السجل لارتباطه بفواتير أو ديون. يمكنك تعديل بياناته فقط.',
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تأكيد الحذف'),
        content: Text('هل تريد حذف "$name"؟'),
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
    if (confirmed != true) return;
    final deletedParty = Map<String, dynamic>.from(row);
    setState(() {
      data[key]!.remove(row);
      _appendAudit(
        'حذف',
        key,
        recordId: row['id']?.toString() ?? '$key:$name',
        details: {'name': name, 'deletedRecord': deletedParty},
      );
    });
    await _queueSyncOperation(
      action: 'delete',
      section: key,
      recordId: row['id']?.toString() ?? '$key:$name',
      payload: {'deletedRecord': Map<String, dynamic>.from(row)},
    );
    await saveData();
    msg('تم حذف السجل');
  }

  double partyBalance(String name, String direction) {
    return data['debts']!
        .where((d) => d['party'] == name && d['direction'] == direction)
        .fold<double>(0, (total, d) => total + n(d['remaining']));
  }

  Future<void> addDebtPayment() async {
    if (!hasPagePermission(8)) {
      msg('ليس لديك صلاحية لتنفيذ هذه العملية');
      return;
    }
    final first = await form(
      title: 'تسديد دين',
      fields: [
        FormInput(
          'direction',
          'نوع التسديد',
          options: const ['لنا', 'علينا'],
          initial: 'لنا',
        ),
      ],
    );
    if (first == null) return;
    final isCustomer = first['direction'] == 'لنا';
    final names = (data[isCustomer ? 'customers' : 'suppliers'] ?? [])
        .map((e) => e['name']?.toString() ?? '')
        .where((e) => e.trim().isNotEmpty)
        .toSet()
        .toList();
    if (!isCustomer) {
      // اسم المورد الافتراضي المستخدم في فواتير الشراء يجب أن يكون قابلاً للاختيار هنا.
      if (!names.contains('مورد عام')) names.insert(0, 'مورد عام');
      for (final debt in data['debts']!) {
        final party = debt['party']?.toString() ?? '';
        if (debt['direction'] == 'out' &&
            party.trim().isNotEmpty &&
            !names.contains(party)) {
          names.add(party);
        }
      }
    }
    if (names.isEmpty) {
      msg(isCustomer ? 'لا يوجد عملاء مسجلون' : 'لا يوجد موردون مسجلون');
      return;
    }
    final partyForm = await form(
      title: isCustomer ? 'اختر العميل' : 'اختر المورد',
      fields: [
        FormInput(
          'party',
          isCustomer ? 'اسم العميل' : 'اسم المورد',
          options: names,
        ),
      ],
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
    if (amount <= 0) {
      msg('أدخل مبلغاً صحيحاً');
      return;
    }
    final direction = isCustomer ? 'in' : 'out';
    final party = partyForm['party']!;
    final partyDebts =
        data['debts']!
            .where(
              (debt) =>
                  debt['party'] == party &&
                  debt['direction'] == direction &&
                  n(debt['remaining']) > 0.000001,
            )
            .toList()
          ..sort(
            (a, b) => (rowDate(a) ?? DateTime(2100)).compareTo(
              rowDate(b) ?? DateTime(2100),
            ),
          );
    final outstanding = partyDebts.fold<double>(
      0,
      (sum, debt) => sum + n(debt['remaining']),
    );
    if (outstanding <= 0.000001) {
      msg('لا يوجد رصيد مستحق لهذا الطرف');
      return;
    }
    if (amount > outstanding + 0.000001) {
      msg('مبلغ التسديد أكبر من إجمالي الدين المتبقي: ${money(outstanding)}');
      return;
    }
    if (direction == 'out' && !ensureCashAvailable(amount)) return;
    final before = partyDebts
        .map((debt) => Map<String, dynamic>.from(debt))
        .toList();
    var remaining = amount;
    for (final debt in partyDebts) {
      if (remaining <= 0.000001) break;
      final old = n(debt['remaining']);
      final paid = old < remaining ? old : remaining;
      debt['remaining'] = old - paid;
      remaining -= paid;
    }
    final paymentId = 'payment-${DateTime.now().microsecondsSinceEpoch}';
    final payment = <String, dynamic>{
      'id': paymentId,
      'direction': direction,
      'party': party,
      'amount': amount,
      'date': details['date'],
      'createdBy': _auditActor(),
      'createdByRole': authenticatedRole.value,
    };
    final after = partyDebts
        .map((debt) => Map<String, dynamic>.from(debt))
        .toList();
    setState(() {
      data['debtPayments']!.add(payment);
      _appendAudit(
        'تسديد دين',
        'debtPayments',
        recordId: paymentId,
        details: {
          'party': party,
          'direction': direction,
          'amount': amount,
          'affectedDebts': before.length,
          'debtsBefore': before,
          'debtsAfter': after,
        },
      );
    });
    await _queueSyncOperation(
      action: 'upsert',
      section: 'debtPayments',
      recordId: paymentId,
      payload: payment,
    );
    for (final debt in partyDebts) {
      await _queueSyncOperation(
        action: 'upsert',
        section: 'debts',
        recordId:
            debt['id']?.toString() ??
            'debt:${debt['direction']}:${debt['party']}:${debt['date']}',
        payload: Map<String, dynamic>.from(debt),
      );
    }
    await saveData();
    msg('تم تسجيل التسديد');
  }

  Future<void> addDebtPaymentForParty(String direction, String party) async {
    if (!hasPagePermission(8)) {
      msg('ليس لديك صلاحية لتنفيذ هذه العملية');
      return;
    }
    final outstanding = partyBalance(party, direction);
    if (outstanding <= 0.000001) {
      msg('لا يوجد رصيد مستحق لهذا الطرف');
      return;
    }
    final details = await form(
      title: 'تسديد دفعة — $party',
      fields: [
        FormInput(
          'amount',
          'مبلغ الدفعة (المتبقي ${money(outstanding)})',
          numeric: true,
        ),
        FormInput('date', 'تاريخ التسديد', initial: today(), isDate: true),
      ],
    );
    if (details == null) return;
    final amount = n(details['amount']);
    if (amount <= 0) {
      msg('أدخل مبلغاً صحيحاً');
      return;
    }
    if (amount > outstanding + 0.000001) {
      msg('مبلغ الدفعة أكبر من إجمالي الدين المتبقي: ${money(outstanding)}');
      return;
    }
    if (direction == 'out' && !ensureCashAvailable(amount)) return;

    var remainingToApply = amount;
    final debts =
        data['debts']!
            .where(
              (d) =>
                  d['party'] == party &&
                  d['direction'] == direction &&
                  n(d['remaining']) > 0.000001,
            )
            .toList()
          ..sort(
            (a, b) => (rowDate(a) ?? DateTime(2100)).compareTo(
              rowDate(b) ?? DateTime(2100),
            ),
          );
    final debtBeforePayment = debts
        .map((d) => Map<String, dynamic>.from(d))
        .toList();
    final paymentId = 'payment-${DateTime.now().microsecondsSinceEpoch}';
    final paymentRecord = <String, dynamic>{
      'id': paymentId,
      'direction': direction,
      'party': party,
      'amount': amount,
      'date': details['date'],
      'createdBy': _auditActor(),
      'createdByRole': authenticatedRole.value,
    };
    setState(() {
      for (final debt in debts) {
        if (remainingToApply <= 0.000001) break;
        final balance = n(debt['remaining']);
        final applied = balance < remainingToApply ? balance : remainingToApply;
        debt['remaining'] = balance - applied;
        remainingToApply -= applied;
      }
      data['debtPayments']!.add(paymentRecord);
      _appendAudit(
        'تسديد دين',
        'debtPayments',
        recordId: paymentId,
        details: {
          'party': party,
          'direction': direction,
          'amount': amount,
          'affectedDebts': debtBeforePayment.length,
          'debtsBefore': debtBeforePayment,
          'debtsAfter': debts
              .map((debt) => Map<String, dynamic>.from(debt))
              .toList(),
        },
      );
    });
    await _queueSyncOperation(
      action: 'upsert',
      section: 'debtPayments',
      recordId: paymentId,
      payload: paymentRecord,
    );
    for (final debt in debts) {
      await _queueSyncOperation(
        action: 'upsert',
        section: 'debts',
        recordId:
            debt['id']?.toString() ??
            'debt:${debt['direction']}:${debt['party']}:${debt['date']}',
        payload: Map<String, dynamic>.from(debt),
      );
    }
    await saveData();
    msg('تم تسجيل الدفعة وتحديث رصيد $party');
  }

  Future<void> showPartyDebtReport(String party, String direction) async {
    final debts =
        data['debts']!
            .where((d) => d['party'] == party && d['direction'] == direction)
            .toList()
          ..sort(
            (a, b) => (rowDate(a) ?? DateTime(2000)).compareTo(
              rowDate(b) ?? DateTime(2000),
            ),
          );
    final payments =
        data['debtPayments']!
            .where((p) => p['party'] == party && p['direction'] == direction)
            .toList()
          ..sort(
            (a, b) => (rowDate(a) ?? DateTime(2000)).compareTo(
              rowDate(b) ?? DateTime(2000),
            ),
          );
    final originalTotal = debts.fold<double>(
      0,
      (sum, d) => sum + n(d['amount']),
    );
    final remainingTotal = debts.fold<double>(
      0,
      (sum, d) => sum + n(d['remaining']),
    );
    final paidTotal = debts.fold<double>(
      0,
      (sum, d) => sum + (n(d['amount']) - n(d['remaining'])),
    );
    final title = direction == 'in'
        ? 'كشف ديون العميل: $party'
        : 'كشف ديون المورد: $party';
    final lines = <String>[
      'اسم الطرف: $party',
      'نوع الحساب: ${direction == 'in' ? 'مبالغ مستحقة لنا' : 'مبالغ مستحقة علينا'}',
      'إجمالي أصل الديون: ${money(originalTotal)}',
      'إجمالي المسدد حسب أرصدة الديون: ${money(paidTotal)}',
      'إجمالي الرصيد المتبقي: ${money(remainingTotal)}',
      'تفاصيل الديون والفواتير:',
      ...debts.map(
        (d) =>
            '${d['date'] ?? 'غير محدد'} — ${d['note'] ?? (d['invoiceId'] != null ? 'فاتورة مرتبطة' : 'دين')}: الأصل ${money(n(d['amount']))}، المسدد ${money(n(d['amount']) - n(d['remaining']))}، المتبقي ${money(n(d['remaining']))}',
      ),
      'حركات التسديد المسجلة:',
      if (payments.isEmpty) 'لا توجد حركات تسديد مستقلة مسجلة.',
      ...payments.map(
        (p) => '${p['date'] ?? 'غير محدد'} — دفعة ${money(n(p['amount']))}',
      ),
    ];
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(
            title: Text(title),
            actions: [
              IconButton(
                tooltip: 'طباعة',
                icon: const Icon(Icons.print_outlined),
                onPressed: () => printPdfReport(
                  title,
                  lines,
                  debts.isEmpty
                      ? dateOnly(DateTime.now())
                      : (rowDate(debts.first) ?? dateOnly(DateTime.now())),
                  dateOnly(DateTime.now()),
                ),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              Card(
                child: Table(
                  border: TableBorder.all(color: Colors.black12),
                  columnWidths: const {
                    0: FlexColumnWidth(1.3),
                    1: FlexColumnWidth(2),
                  },
                  children: [
                    const TableRow(
                      decoration: BoxDecoration(color: Color(0xFFF0EBDD)),
                      children: [
                        Padding(
                          padding: EdgeInsets.all(8),
                          child: Text(
                            'البيان',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        Padding(
                          padding: EdgeInsets.all(8),
                          child: Text(
                            'المبلغ',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                    ...[
                      ('إجمالي أصل الديون', money(originalTotal)),
                      ('إجمالي المسدد', money(paidTotal)),
                      ('الرصيد المتبقي', money(remainingTotal)),
                    ].map(
                      (r) => TableRow(
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(8),
                            child: Text(r.$1),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(8),
                            child: Text(
                              r.$2,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              heading(
                'تفاصيل الديون والفواتير',
                'جميع الديون المسجلة لهذا الطرف',
              ),
              if (debts.isEmpty)
                const Text('لا توجد ديون مسجلة.')
              else
                ...debts.map(
                  (d) => Card(
                    child: ListTile(
                      title: Text(
                        '${d['note'] ?? 'دين'} • ${d['date'] ?? 'غير محدد'}',
                      ),
                      subtitle: Text(
                        'الأصل ${money(n(d['amount']))} • المسدد ${money(n(d['amount']) - n(d['remaining']))}',
                      ),
                      trailing: Text(
                        money(n(d['remaining'])),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ),
              const Divider(),
              heading('حركات التسديد', 'الدفعات المسجلة لهذا الطرف'),
              if (payments.isEmpty)
                const Text('لا توجد حركات تسديد مستقلة مسجلة.')
              else
                ...payments.map(
                  (p) => Card(
                    child: ListTile(
                      title: Text('دفعة • ${p['date'] ?? 'غير محدد'}'),
                      trailing: Text(money(n(p['amount']))),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Map<String, double> _debtTotalsByParty(String direction) {
    final totals = <String, double>{};
    for (final debt in data['debts']!.where(
      (d) => d['direction'] == direction && n(d['remaining']) > 0.000001,
    )) {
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
      if (debt['direction'] != direction ||
          invoiceId.isEmpty ||
          party.isEmpty ||
          remaining <= 0.000001)
        continue;
      totals[party] = (totals[party] ?? 0) + remaining;
    }
    final rows = totals.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final search = TextEditingController();
    String sortKey = 'name';
    bool sortAscending = true;
    final List<Map<String, dynamic>> sortRules = [
      {'key': 'name', 'ascending': true},
    ];
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (pageContext) => StatefulBuilder(
          builder: (pageContext, refresh) {
            final filtered = rows
                .where(
                  (row) => row.key.toLowerCase().contains(
                    search.text.trim().toLowerCase(),
                  ),
                )
                .toList();
            filtered.sort((a, b) {
              for (final rule in sortRules) {
                final result = rule['key'] == 'balance'
                    ? a.value.compareTo(b.value)
                    : a.key.toLowerCase().compareTo(b.key.toLowerCase());
                if (result != 0)
                  return (rule['ascending'] as bool) ? result : -result;
              }
              return 0;
            });
            void changeDebtSort(String key) {
              refresh(() {
                final index = sortRules.indexWhere(
                  (rule) => rule['key'] == key,
                );
                if (index >= 0) {
                  sortRules[index]['ascending'] =
                      !(sortRules[index]['ascending'] as bool);
                } else {
                  sortRules.add({'key': key, 'ascending': true});
                }
                sortKey = sortRules.first['key'] as String;
                sortAscending = sortRules.first['ascending'] as bool;
              });
            }

            final lines = <String>[
              title,
              ...filtered.map((row) => '${row.key}: ${money(row.value)}'),
            ];
            return Scaffold(
              appBar: AppBar(
                title: Text(title),
                actions: [
                  IconButton(
                    tooltip: 'طباعة',
                    icon: const Icon(Icons.print_outlined),
                    onPressed: () => printPdfReport(
                      title,
                      lines,
                      dateOnly(DateTime.now()),
                      dateOnly(DateTime.now()),
                    ),
                  ),
                ],
              ),
              body: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: TextField(
                      controller: search,
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        hintText: isCustomer
                            ? 'ابحث عن اسم الزبون'
                            : 'ابحث عن اسم المورد',
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (_) => refresh(() {}),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        const Text(
                          'لإضافة معيار فرعي اضغط عنوان العمود الآخر:',
                        ),
                        ...sortRules.asMap().entries.map(
                          (entry) => Chip(
                            label: Text(
                              '${entry.key + 1}. ${entry.value['key'] == 'name' ? 'اسم الطرف' : 'إجمالي الدين'} ${entry.value['ascending'] == true ? '↑' : '↓'}',
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => refresh(() {
                            sortRules
                              ..clear()
                              ..add({'key': 'name', 'ascending': true});
                            sortKey = 'name';
                            sortAscending = true;
                          }),
                          child: const Text('إعادة الترتيب الافتراضي'),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: filtered.isEmpty
                        ? const Center(
                            child: Text(
                              'لا توجد فواتير آجلة متبقية مطابقة للبحث.',
                            ),
                          )
                        : SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            scrollDirection: Axis.horizontal,
                            child: SingleChildScrollView(
                              child: ResponsiveDataTable(
                                sortColumnIndex: sortKey == 'name' ? 0 : 1,
                                sortAscending: sortAscending,
                                columns: [
                                  DataColumn(
                                    label: const Text('اسم الطرف'),
                                    onSort: (_, __) => changeDebtSort('name'),
                                  ),
                                  DataColumn(
                                    numeric: true,
                                    label: const Text('إجمالي الدين المتبقي'),
                                    onSort: (_, __) =>
                                        changeDebtSort('balance'),
                                  ),
                                ],
                                rows: filtered
                                    .map(
                                      (row) => DataRow(
                                        onSelectChanged: (_) =>
                                            _showPartyInvoiceDebts(
                                              row.key,
                                              direction,
                                            ),
                                        cells: [
                                          DataCell(
                                            Text(row.key),
                                            onTap: () => _showPartyInvoiceDebts(
                                              row.key,
                                              direction,
                                            ),
                                          ),
                                          DataCell(
                                            Text(money(row.value)),
                                            onTap: () => _showPartyInvoiceDebts(
                                              row.key,
                                              direction,
                                            ),
                                          ),
                                        ],
                                      ),
                                    )
                                    .toList(),
                              ),
                            ),
                          ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
    search.dispose();
  }

  Future<void> _showPartyInvoiceDebts(String party, String direction) async {
    final debts =
        data['debts']!
            .where(
              (debt) =>
                  debt['direction'] == direction &&
                  debt['party'] == party &&
                  (debt['invoiceId']?.toString().isNotEmpty ?? false) &&
                  n(debt['remaining']) > 0.000001,
            )
            .toList()
          ..sort(
            (a, b) => (rowDate(b) ?? DateTime(2000)).compareTo(
              rowDate(a) ?? DateTime(2000),
            ),
          );
    final title = direction == 'in'
        ? 'الفواتير الآجلة للزبون: $party'
        : 'الفواتير الآجلة للمورد: $party';
    final original = debts.fold<double>(
      0,
      (sum, debt) => sum + n(debt['amount']),
    );
    final remaining = debts.fold<double>(
      0,
      (sum, debt) => sum + n(debt['remaining']),
    );
    final lines = <String>[
      'الطرف: $party',
      'إجمالي أصل الفواتير: ${money(original)}',
      'إجمالي المتبقي: ${money(remaining)}',
      ...debts.map(
        (debt) =>
            '${debt['date'] ?? 'غير محدد'} — رقم الفاتورة ${debt['invoiceId']} — الأصل ${money(n(debt['amount']))} — المسدد ${money(n(debt['amount']) - n(debt['remaining']))} — المتبقي ${money(n(debt['remaining']))}',
      ),
    ];
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(
            title: Text(title),
            actions: [
              IconButton(
                tooltip: 'طباعة / PDF',
                icon: const Icon(Icons.picture_as_pdf_outlined),
                onPressed: () => printPdfReport(
                  title,
                  lines,
                  debts.isEmpty
                      ? dateOnly(DateTime.now())
                      : (rowDate(debts.last) ?? dateOnly(DateTime.now())),
                  dateOnly(DateTime.now()),
                ),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              Card(
                child: ListTile(
                  title: const Text('إجمالي أصل الفواتير الآجلة'),
                  trailing: Text(money(original)),
                ),
              ),
              Card(
                child: ListTile(
                  title: const Text('إجمالي المتبقي'),
                  trailing: Text(
                    money(remaining),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              if (debts.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('لا توجد فواتير آجلة متبقية لهذا الطرف.'),
                ),
              ...debts.map(
                (debt) => Card(
                  child: ListTile(
                    title: Text(
                      'فاتورة ${debt['invoiceId']} • ${debt['date'] ?? 'غير محدد'}',
                    ),
                    subtitle: Text(
                      'الأصل: ${money(n(debt['amount']))} • المسدد: ${money(n(debt['amount']) - n(debt['remaining']))}',
                    ),
                    trailing: Text(
                      money(n(debt['remaining'])),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<String?> _chooseDebtParty(String direction) async {
    final isCustomer = direction == 'in';
    final key = isCustomer ? 'customers' : 'suppliers';
    final names = <String>{
      if (isCustomer) 'زبون نقدي' else 'مورد عام',
      ...data[key]!.map((e) => e['name']?.toString() ?? ''),
      ...data['debts']!
          .where((d) => d['direction'] == direction)
          .map((d) => d['party']?.toString() ?? ''),
    }..removeWhere((name) => name.trim().isEmpty);
    final sortedNames = names.toList()..sort();
    if (sortedNames.isEmpty) {
      msg(
        isCustomer
            ? 'لا يوجد زبائن مسجلون لاختيار كشف حسابهم'
            : 'لا يوجد موردون مسجلون لاختيار كشف حسابهم',
      );
      return null;
    }
    final search = TextEditingController();
    final selected = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          final filtered = sortedNames
              .where(
                (name) => name.toLowerCase().contains(
                  search.text.trim().toLowerCase(),
                ),
              )
              .toList();
          return AlertDialog(
            title: Text(isCustomer ? 'اختر الزبون' : 'اختر المورد'),
            content: SizedBox(
              width: 480,
              height: 420,
              child: Column(
                children: [
                  TextField(
                    controller: search,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: isCustomer
                          ? 'ابحث عن اسم الزبون'
                          : 'ابحث عن اسم المورد',
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (_) => refresh(() {}),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: filtered.isEmpty
                        ? const Center(child: Text('لا توجد نتائج'))
                        : ListView.builder(
                            itemCount: filtered.length,
                            itemBuilder: (_, i) => ListTile(
                              title: Text(filtered[i]),
                              onTap: () => Navigator.pop(ctx, filtered[i]),
                            ),
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إلغاء'),
              ),
            ],
          );
        },
      ),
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
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(
            title: Text(title),
            actions: [
              IconButton(
                tooltip: 'طباعة / PDF',
                icon: const Icon(Icons.picture_as_pdf_outlined),
                onPressed: () => printPdfReport(
                  title,
                  lines,
                  dateOnly(DateTime.now()),
                  dateOnly(DateTime.now()),
                ),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              Card(
                child: ListTile(
                  title: const Text('إجمالي الديون لنا'),
                  subtitle: const Text('المبالغ المستحقة عند الزبائن'),
                  trailing: Text(
                    money(receivables),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.green,
                      fontSize: 17,
                    ),
                  ),
                ),
              ),
              Card(
                child: ListTile(
                  title: const Text('إجمالي الديون علينا'),
                  subtitle: const Text('المبالغ المستحقة للموردين'),
                  trailing: Text(
                    money(payables),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.redAccent,
                      fontSize: 17,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => _showDebtPartyTable('in'),
                icon: const Icon(Icons.people),
                label: const Text('ديون الزبائن'),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: () => _showDebtPartyTable('out'),
                icon: const Icon(Icons.local_shipping),
                label: const Text('ديون الموردين'),
              ),
              const Divider(height: 28),
              OutlinedButton.icon(
                onPressed: () => _openDebtStatement('in'),
                icon: const Icon(Icons.person_search),
                label: const Text('كشف حساب زبون'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => _openDebtStatement('out'),
                icon: const Icon(Icons.manage_search),
                label: const Text('كشف حساب مورد'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------- الأصناف ----------------

  Future<bool> _trialAllows(String operation) async {
    if (permanentLicenseActive.value) return true;
    if (!trialRecordValid.value) {
      msg(
        'تعذر التحقق من سجل التجربة المحفوظ على هذا الجهاز. لن نبدأ تجربة جديدة تلقائياً؛ يرجى التواصل مع مسؤول التطبيق.',
      );
      return false;
    }
    final prefs = await SharedPreferences.getInstance();
    String? secureRecordRaw;
    try {
      secureRecordRaw = await _licenseSecureStorage.read(
        key: _trialSecureRecordKey,
      );
    } catch (_) {
      trialRecordValid.value = false;
      msg(
        'تعذر قراءة سجل التجربة الآمن على هذا الجهاز. يرجى التواصل مع مسؤول التطبيق.',
      );
      return false;
    }
    Map<String, dynamic>? secureRecord;
    try {
      if (secureRecordRaw != null) {
        secureRecord = Map<String, dynamic>.from(
          jsonDecode(secureRecordRaw) as Map,
        );
      }
    } catch (_) {
      secureRecord = null;
    }
    if (secureRecord == null ||
        secureRecord['version'] != 1 ||
        secureRecord['device_id']?.toString() != _trialDeviceId) {
      trialRecordValid.value = false;
      msg(
        'تعذر التحقق من سجل التجربة المحفوظ على هذا الجهاز. لن نبدأ تجربة جديدة تلقائياً؛ يرجى التواصل مع مسؤول التطبيق.',
      );
      return false;
    }
    final rawStart = secureRecord['started_at']?.toString() ??
        prefs.getString(_trialStartedAtKey);
    final startedAt = rawStart == null
        ? null
        : DateTime.tryParse(rawStart)?.toUtc();
    if (startedAt == null) {
      msg('تعذر التحقق من تاريخ بدء التجربة. يرجى التواصل مع مسؤول التطبيق.');
      return false;
    }
    final elapsed = DateTime.now().toUtc().difference(startedAt);
    if (elapsed >= _trialDuration) {
      msg(
        'انتهت فترة التجربة المجانية. يلزم تفعيل التطبيق لمتابعة إضافة $operation.',
      );
      return false;
    }
    final storedItemCount = int.tryParse(
      secureRecord['item_count']?.toString() ?? '0',
    ) ?? 0;
    final storedSaleCount = int.tryParse(
      secureRecord['sale_count']?.toString() ?? '0',
    ) ?? 0;
    if (operation == 'الأصناف' &&
        math.max(storedItemCount, data['items']!.length) >= _trialItemLimit) {
      msg(
        'وصلت إلى الحد التجريبي: $_trialItemLimit أصناف. فعّل التطبيق لإضافة المزيد.',
      );
      return false;
    }
    if (operation == 'المبيعات') {
      final invoiceIds = <String>{};
      for (final row in data['sales']!) {
        if (row['isCancelled'] == true ||
            row['status']?.toString() == 'cancelled' ||
            row['status']?.toString() == 'ملغاة')
          continue;
        final id =
            (row['invoiceId'] ?? row['invoiceNumber'] ?? row['createdAt'] ?? '')
                .toString();
        if (id.isNotEmpty) invoiceIds.add(id);
      }
      if (math.max(storedSaleCount, invoiceIds.length) >= _trialSaleLimit) {
        msg(
          'وصلت إلى الحد التجريبي: $_trialSaleLimit فواتير مبيعات. فعّل التطبيق لإضافة المزيد.',
        );
        return false;
      }
    }
    return true;
  }

  Future<void> addItem() async {
    if (!hasPagePermission(14)) {
      msg('ليس لديك صلاحية لتنفيذ هذه العملية');
      return;
    }
    if (!await _trialAllows('الأصناف')) return;
    final v = await form(
      title: 'إضافة صنف',
      fields: [
        FormInput('name', 'اسم الصنف'),
        FormInput('barcode', 'رقم الصنف', required: false, isBarcode: true),
        FormInput('type', 'التصنيف', options: types, initial: 'عام'),
        FormInput(
          'unit',
          'الوحدة الأساسية',
          options: units,
          initial: defaultUnit,
        ),
        FormInput(
          'extraUnits',
          'الوحدات الفرعية: عددها في الوحدة الأساسية (مثال: غرام=1000 إذا الأساسي كغ)',
          required: false,
        ),
        FormInput('purchasePrice', 'سعر الشراء الافتراضي', numeric: true),
        FormInput('salePrice', 'سعر البيع الافتراضي', numeric: true),
        FormInput(
          'minStock',
          'الحد الأدنى للمخزون',
          numeric: true,
          initial: '0',
        ),
      ],
    );

    if (v == null) return;
    if (n(v['minStock']) < 0) {
      msg('الحد الأدنى للمخزون لا يمكن أن يكون سالباً');
      return;
    }
    final barcode = (v['barcode'] ?? '').trim();
    if (barcode.isNotEmpty &&
        data['items']!.any(
          (e) => (e['barcode'] ?? '').toString().trim() == barcode,
        )) {
      msg('هذا الباركود مرتبط بصنف آخر');
      return;
    }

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
      'barcode': barcode,
      'units': extraUnits,
      'purchasePrice': n(v['purchasePrice']),
      'salePrice': n(v['salePrice']),
      'minStock': n(v['minStock']),
      'date': today(),
    });

    msg('تمت إضافة الصنف');
  }

  Future<void> editItem(Map<String, dynamic> item) async {
    if (!hasPagePermission(14)) {
      msg('ليس لديك صلاحية لتنفيذ هذه العملية');
      return;
    }
    final oldName = item['name']?.toString() ?? '';
    final oldType = normalizeType(item['type']);
    final itemTypes = [...types];
    if (!itemTypes.contains(oldType)) itemTypes.insert(0, oldType);
    final itemUnitOptions = [...units];
    final oldUnit = item['unit']?.toString() ?? defaultUnit;
    if (!itemUnitOptions.contains(oldUnit)) itemUnitOptions.insert(0, oldUnit);
    final extraUnits = item['units'] is List
        ? (item['units'] as List)
              .whereType<Map>()
              .map((e) => '${e['name']}=${e['factor']}')
              .join('، ')
        : '';
    final v = await form(
      title: 'تعديل بيانات الصنف',
      fields: [
        FormInput('name', 'اسم الصنف', initial: oldName),
        FormInput(
          'barcode',
          'رقم الصنف',
          initial: item['barcode']?.toString() ?? '',
          required: false,
          isBarcode: true,
        ),
        FormInput('type', 'التصنيف', options: itemTypes, initial: oldType),
        FormInput(
          'unit',
          'الوحدة الأساسية',
          options: itemUnitOptions,
          initial: oldUnit,
        ),
        FormInput(
          'extraUnits',
          'الوحدات الفرعية: غرام=1000 إذا الأساسي كغ',
          initial: extraUnits,
          required: false,
        ),
        FormInput(
          'purchasePrice',
          'سعر الشراء الافتراضي',
          numeric: true,
          initial: n(item['purchasePrice']).toString(),
        ),
        FormInput(
          'salePrice',
          'سعر البيع الافتراضي',
          numeric: true,
          initial: n(item['salePrice']).toString(),
        ),
        FormInput(
          'minStock',
          'الحد الأدنى للمخزون',
          numeric: true,
          initial: n(item['minStock']).toString(),
        ),
      ],
    );
    if (v == null) return;
    if (n(v['minStock']) < 0) {
      msg('الحد الأدنى للمخزون لا يمكن أن يكون سالباً');
      return;
    }
    final newName = (v['name'] ?? '').trim();
    final newBarcode = (v['barcode'] ?? '').trim();
    if (newBarcode.isNotEmpty &&
        data['items']!.any(
          (e) =>
              !identical(e, item) &&
              (e['barcode'] ?? '').toString().trim() == newBarcode,
        )) {
      msg('هذا الباركود مرتبط بصنف آخر');
      return;
    }
    if (newName.isEmpty) {
      msg('أدخل اسم الصنف');
      return;
    }
    final newType = normalizeType(v['type']);
    if (v['unit'] != oldUnit) {
      var hasUnitHistory = <String>['purchases', 'sales', 'stockIssues'].any(
        (key) => data[key]!.any(
          (row) =>
              row['name'] == oldName && normalizeType(row['type']) == oldType,
        ),
      );
      if (hasUnitHistory) {
        msg(
          'لا يمكن تغيير الوحدة الأساسية بعد وجود حركات مرتبطة بالصنف؛ يمكنك تعديل الوحدات الفرعية ومعاملاتها مع بقاء الوحدة الأساسية ثابتة.',
        );
        return;
      }
    }
    if (newType != oldType) {
      var hasHistory = false;
      for (final key in ['purchases', 'sales', 'stockIssues']) {
        if (data[key]!.any(
          (row) =>
              row['name'] == oldName && normalizeType(row['type']) == oldType,
        ))
          hasHistory = true;
      }
      if (hasHistory) {
        msg(
          'لا يمكن تغيير تصنيف صنف مرتبط بحركات سابقة؛ يمكنك تعديل الاسم والأسعار والوحدات مع الحفاظ على سجلاته.',
        );
        return;
      }
    }
    if (data['items']!.any(
      (e) =>
          !identical(e, item) &&
          e['name'] == newName &&
          normalizeType(e['type']) == newType,
    )) {
      msg('يوجد صنف آخر بالاسم والتصنيف نفسيهما');
      return;
    }
    final parsedUnits = <Map<String, dynamic>>[];
    final rawUnits = (v['extraUnits'] ?? '').trim();
    if (rawUnits.isNotEmpty) {
      for (final part in rawUnits.split(RegExp(r'[,،]'))) {
        final pair = part.split('=');
        if (pair.length != 2 || pair[0].trim().isEmpty || n(pair[1]) <= 0) {
          msg('صيغة الوحدات الإضافية غير صحيحة. استخدم: قطعة=12، علبة=6');
          return;
        }
        parsedUnits.add({'name': pair[0].trim(), 'factor': n(pair[1])});
      }
    }
    final itemBefore = Map<String, dynamic>.from(item);
    final renamedRows = <String, List<Map<String, dynamic>>>{
      'purchases': [],
      'sales': [],
      'stockIssues': [],
      'expenses': [],
    };
    setState(() {
      item['name'] = newName;
      item['barcode'] = newBarcode;
      item['type'] = newType;
      item['unit'] = v['unit'];
      item['units'] = parsedUnits;
      item['purchasePrice'] = n(v['purchasePrice']);
      item['salePrice'] = n(v['salePrice']);
      item['minStock'] = n(v['minStock']);
      if (oldName != newName || oldType != newType) {
        for (final key in ['purchases', 'sales', 'stockIssues']) {
          for (final row in data[key]!) {
            if (row['name'] == oldName &&
                normalizeType(row['type']) == oldType) {
              row['name'] = newName;
              row['type'] = newType;
              renamedRows[key]!.add(Map<String, dynamic>.from(row));
            }
          }
        }
        for (final issue in renamedRows['stockIssues']!) {
          final issueId = issue['issueId']?.toString();
          for (final expense in data['expenses']!) {
            if (expense['isStockIssue'] == true &&
                expense['expenseId']?.toString() == issueId) {
              final oldExpenseName = expense['name']?.toString() ?? '';
              final separator = oldExpenseName.indexOf(' - ');
              final prefix = separator >= 0
                  ? oldExpenseName.substring(0, separator)
                  : 'استهلاك مخزني';
              expense['name'] = '$prefix - $newName';
              renamedRows['expenses']!.add(Map<String, dynamic>.from(expense));
            }
          }
        }
      }
      _appendAudit(
        'تعديل',
        'items',
        recordId: item['id']?.toString(),
        details: {
          'before': itemBefore,
          'after': Map<String, dynamic>.from(item),
          'renamedPurchases': renamedRows['purchases']!.length,
          'renamedSales': renamedRows['sales']!.length,
          'renamedStockIssues': renamedRows['stockIssues']!.length,
          'renamedLinkedExpenses': renamedRows['expenses']!.length,
        },
      );
    });
    await _queueSyncOperation(
      action: 'upsert',
      section: 'items',
      recordId: item['id']?.toString() ?? 'item:$newType:$newName',
      payload: Map<String, dynamic>.from(item),
    );
    for (final key in ['purchases', 'sales']) {
      final invoiceIds = renamedRows[key]!
          .map((row) => row['invoiceId']?.toString() ?? '')
          .where((id) => id.isNotEmpty)
          .toSet();
      for (final invoiceId in invoiceIds) {
        final group = invoiceGroups(key)
            .where((entry) => entry['invoiceId']?.toString() == invoiceId)
            .toList();
        if (group.isNotEmpty) {
          final invoice = group.first;
          await _queueSyncOperation(
            action: 'upsert',
            section: key,
            recordId: invoiceId,
            payload: {
              'invoiceId': invoiceId,
              'invoiceNumber': invoice['invoiceNumber'],
              'rows': invoice['rows'],
              'date': invoice['date'],
              'party': invoice['party'],
            },
          );
        }
      }
    }
    for (final section in ['stockIssues', 'expenses']) {
      for (final row in renamedRows[section]!) {
        final id =
            row['issueId']?.toString() ??
            row['expenseId']?.toString() ??
            row['id']?.toString() ??
            '${row['date']}:${row['name']}';
        await _queueSyncOperation(
          action: 'upsert',
          section: section,
          recordId: id,
          payload: row,
        );
      }
    }
    await saveData();
    msg('تم تعديل الصنف وتحديث ارتباطاته');
  }

  // ---------------- الصندوق ----------------

  double get totalSales => data['sales']!.fold(0, (a, b) => a + n(b['total']));

  double get totalPurchases =>
      data['purchases']!.fold(0, (a, b) => a + n(b['total']));

  double get totalExpenses =>
      data['expenses']!.fold(0, (a, b) => a + n(b['amount']));

  double get cashBalance {
    double balance = 0;
    for (final invoice in invoiceGroups('sales')) {
      final rows = (invoice['rows'] as List).cast<Map<String, dynamic>>();
      if (rows.isEmpty) continue;
      final first = rows.first;
      if (first.containsKey('paidAmount'))
        balance += n(first['paidAmount']);
      else if (first['payment'] != 'آجل')
        balance += rows.fold<double>(0, (a, r) => a + n(r['total']));
    }
    for (final invoice in invoiceGroups('purchases')) {
      final rows = (invoice['rows'] as List).cast<Map<String, dynamic>>();
      if (rows.isEmpty) continue;
      final first = rows.first;
      if (first.containsKey('paidAmount'))
        balance -= n(first['paidAmount']);
      else if (first['payment'] != 'آجل')
        balance -= rows.fold<double>(0, (a, r) => a + n(r['total']));
    }
    for (final e in data['expenses']!) {
      if (e['payment'] != 'آجل' && e['payment'] != 'داخلي')
        balance -= n(e['amount']);
    }
    for (final p in data['debtPayments']!) {
      if (p['direction'] == 'in') balance += n(p['amount']);
      if (p['direction'] == 'out') balance -= n(p['amount']);
    }
    for (final m in data['cashMovements']!) {
      if (m['type'] == 'إيداع') balance += n(m['amount']);
      if (m['type'] == 'سحب شخصي') balance -= n(m['amount']);
    }
    return balance;
  }

  bool ensureCashAvailable(double required, {double? available}) {
    final currentAvailable = available ?? cashBalance;
    if (required > currentAvailable + 0.000001) {
      msg(
        'رصيد الصندوق غير كافٍ. المتاح: ${money(currentAvailable)}، والمطلوب: ${money(required)}',
      );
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
          decoration: const InputDecoration(
            labelText: 'كلمة المرور',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (value) => Navigator.pop(ctx, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('تأكيد'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  bool _cashPasswordIsConfigured() =>
      (settings['cashPasswordHash']?.toString().isNotEmpty ?? false) ||
      (settings['cashPassword']?.toString().isNotEmpty ?? false);

  bool _cashPasswordMatches(String entered) {
    final hash = settings['cashPasswordHash']?.toString() ?? '';
    final salt = settings['cashPasswordSalt']?.toString() ?? '';
    if (hash.isNotEmpty && salt.isNotEmpty) {
      return sha256.convert(utf8.encode('$salt:$entered')).toString() == hash;
    }
    // Backward compatibility for installations that still have a legacy password.
    return entered == (settings['cashPassword']?.toString() ?? '');
  }

  Future<void> _ensureCashPasswordVerifier() async {
    final legacy = settings['cashPassword']?.toString() ?? '';
    final existingHash = settings['cashPasswordHash']?.toString() ?? '';
    if (legacy.isEmpty || existingHash.isNotEmpty) return;
    final random = math.Random.secure();
    final salt = base64Url
        .encode(List<int>.generate(24, (_) => random.nextInt(256)))
        .replaceAll('=', '');
    setState(() {
      settings['cashPasswordSalt'] = salt;
      settings['cashPasswordHash'] =
          sha256.convert(utf8.encode('$salt:$legacy')).toString();
      settings.remove('cashPassword');
    });
    await saveData();
  }

  Map<String, dynamic> _businessSettingsForSync() {
    final shared = Map<String, dynamic>.from(settings);
    // Never transmit the legacy plaintext field. New installations sync only
    // a salted one-way verifier so the employee can validate locally.
    shared.remove('cashPassword');
    shared.remove('cashPasswordLegacy');
    return shared;
  }

  Future<void> _broadcastBusinessSettings() async {
    if (authenticatedRole.value != 'manager') return;
    final payload = _businessSettingsForSync();
    for (final entry in _authorizedSyncConnections.entries.toList()) {
      try {
        await _bluetoothSync.send(entry.key, {
          'type': 'businessSettingsUpdate',
          'protocol': 1,
          'workspaceId': (await _currentLoginAccount())['workspaceId']?.toString(),
          'businessSettings': payload,
        });
      } catch (_) {
        // The normal sync retry/reconnect path will deliver settings on reconnect.
      }
    }
  }

  Future<bool> _authorizeCashAction() async {
    if (!_cashPasswordIsConfigured()) {
      msg('يجب تعيين كلمة مرور الصندوق من الإعدادات أولاً');
      return false;
    }
    final entered = await _promptCashPassword('تأكيد صلاحية عملية الصندوق');
    if (entered == null) return false;
    if (!_cashPasswordMatches(entered)) {
      msg('كلمة المرور غير صحيحة، لم يتم تنفيذ العملية');
      return false;
    }
    return true;
  }

  Future<void> setCashPassword() async {
    if (authenticatedRole.value != 'manager') {
      msg('تغيير كلمة مرور الصندوق متاح للمدير فقط');
      return;
    }
    if (authenticatedRole.value != 'manager') {
      msg('تغيير كلمة مرور الصندوق متاح للمدير فقط');
      return;
    }
    final hasOldPassword = _cashPasswordIsConfigured();
    if (hasOldPassword) {
      final current = await _promptCashPassword('أدخل كلمة المرور الحالية');
      if (current == null) return;
      if (!_cashPasswordMatches(current)) {
        msg('كلمة المرور الحالية غير صحيحة');
        return;
      }
    }
    final first = TextEditingController();
    final second = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(
          !hasOldPassword
              ? 'تعيين كلمة مرور الصندوق'
              : 'تغيير كلمة مرور الصندوق',
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: first,
              obscureText: true,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'كلمة المرور الجديدة',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: second,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'تأكيد كلمة المرور',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(
              ctx,
              first.text == second.text && first.text.trim().isNotEmpty
                  ? first.text
                  : '',
            ),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    first.dispose();
    second.dispose();
    if (value == null) return;
    if (value.isEmpty) {
      msg('كلمتا المرور غير متطابقتين أو كلمة المرور فارغة');
      return;
    }
    final random = math.Random.secure();
    final salt = base64Url
        .encode(List<int>.generate(24, (_) => random.nextInt(256)))
        .replaceAll('=', '');
    final hash = sha256.convert(utf8.encode('$salt:$value')).toString();
    setState(() {
      settings.remove('cashPassword');
      settings['cashPasswordSalt'] = salt;
      settings['cashPasswordHash'] = hash;
    });
    await saveData();
    await _broadcastBusinessSettings();
    msg('تم حفظ كلمة مرور الصندوق ومزامنتها مع أجهزة الموظفين');
  }

  Future<void> addCashMovement() async {
    if (!hasPagePermission(9)) {
      msg('ليس لديك صلاحية لتنفيذ هذه العملية');
      return;
    }
    if (!await _authorizeCashAction()) return;
    final v = await form(
      title: 'حركة الصندوق',
      fields: [
        FormInput(
          'type',
          'نوع الحركة',
          options: const ['إيداع', 'سحب شخصي'],
          initial: 'إيداع',
        ),
        FormInput('amount', 'المبلغ', numeric: true),
        FormInput('note', 'البيان', required: false),
        FormInput('date', 'التاريخ', initial: today(), isDate: true),
      ],
    );

    if (v == null) return;

    final amount = n(v['amount']);
    if (amount <= 0) {
      msg('أدخل مبلغاً صحيحاً');
      return;
    }

    if (v['type'] == 'سحب شخصي' && !ensureCashAvailable(amount)) return;

    await addRecord('cashMovements', {...v, 'amount': amount});
  }

  Future<void> editCashMovement(Map<String, dynamic> movement) async {
    if (!hasPagePermission(9)) {
      msg('ليس لديك صلاحية لتنفيذ هذه العملية');
      return;
    }
    if (!await _authorizeCashAction()) return;
    final oldType = movement['type']?.toString() ?? 'إيداع';
    final oldAmount = n(movement['amount']);
    final balanceWithoutThisMovement =
        cashBalance + (oldType == 'إيداع' ? -oldAmount : oldAmount);
    final v = await form(
      title: 'تعديل حركة الصندوق',
      fields: [
        FormInput(
          'type',
          'نوع الحركة',
          options: const ['إيداع', 'سحب شخصي'],
          initial: oldType,
        ),
        FormInput(
          'amount',
          'المبلغ',
          numeric: true,
          initial: oldAmount.toString(),
        ),
        FormInput(
          'note',
          'البيان',
          initial: movement['note']?.toString() ?? '',
          required: false,
        ),
        FormInput(
          'date',
          'التاريخ',
          initial: movement['date']?.toString() ?? today(),
          isDate: true,
        ),
      ],
    );
    if (v == null) return;
    final amount = n(v['amount']);
    if (amount <= 0) {
      msg('أدخل مبلغاً صحيحاً');
      return;
    }
    final newEffect = v['type'] == 'إيداع' ? amount : -amount;
    if (balanceWithoutThisMovement + newEffect < -0.000001) {
      msg('لا يمكن تعديل الحركة لأن ذلك سيجعل رصيد الصندوق سالباً');
      return;
    }
    setState(() {
      movement['type'] = v['type'];
      movement['amount'] = amount;
      movement['note'] = v['note'] ?? '';
      movement['date'] = v['date'];
      _appendAudit(
        'تعديل',
        'cashMovements',
        recordId: movement['id']?.toString(),
        details: {
          'amountBefore': oldAmount,
          'amountAfter': amount,
          'typeBefore': oldType,
          'typeAfter': v['type'],
        },
      );
    });
    await _queueSyncOperation(
      action: 'upsert',
      section: 'cashMovements',
      recordId:
          movement['id']?.toString() ??
          'cash-${DateTime.now().microsecondsSinceEpoch}',
      payload: Map<String, dynamic>.from(movement),
    );
    await saveData();
    msg('تم تعديل حركة الصندوق وتحديث الرصيد');
  }

  Future<void> deleteCashMovement(Map<String, dynamic> movement) async {
    if (!hasPagePermission(9)) {
      msg('ليس لديك صلاحية لتنفيذ هذه العملية');
      return;
    }
    if (!await _authorizeCashAction()) return;
    final amount = n(movement['amount']);
    final type = movement['type']?.toString() ?? '';
    final effect = type == 'إيداع' ? amount : -amount;
    final resultingBalance = cashBalance - effect;
    if (resultingBalance < -0.000001) {
      msg(
        'لا يمكن حذف هذا الإيداع لأن رصيد الصندوق سيصبح سالباً. راجع الحركات اللاحقة أولاً.',
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد حذف حركة الصندوق'),
        content: Text(
          'سيتم حذف حركة "$type" بمبلغ ${money(amount)} وتحديث رصيد الصندوق. هل تريد المتابعة؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف الحركة'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() {
      data['cashMovements']!.remove(movement);
      _appendAudit(
        'حذف',
        'cashMovements',
        recordId: movement['id']?.toString(),
        details: {'amount': amount, 'type': movement['type']},
      );
    });
    await _queueSyncOperation(
      action: 'delete',
      section: 'cashMovements',
      recordId:
          movement['id']?.toString() ??
          'cash-${DateTime.now().microsecondsSinceEpoch}',
      payload: {'deletedRecord': Map<String, dynamic>.from(movement)},
    );
    await saveData();
    msg('تم حذف حركة الصندوق وتحديث الرصيد');
  }

  // ---------------- النسخ الاحتياطي والاستعادة ----------------

  Future<void> backupData() async {
    if (authenticatedRole.value != 'manager') {
      msg('إنشاء النسخ الاحتياطية متاح للمدير فقط');
      return;
    }
    try {
      // تشمل النسخة المدير والموظفين المرتبطين بمساحة عمله فقط.
      final currentAccount = await _currentLoginAccount();
      final managerUsername = authenticatedUsername.value.trim().toLowerCase();
      final workspaceId = currentAccount['workspaceId']?.toString().trim() ?? '';
      if (workspaceId.isEmpty) { msg('تعذر تحديد مساحة عمل المدير لإنشاء النسخة.'); return; }
      final prefs = await SharedPreferences.getInstance();
      final allAccounts = (prefs.getStringList(_accountsStorageKey) ?? <String>[]).map((raw) { try { return Map<String, dynamic>.from(jsonDecode(raw) as Map); } catch (_) { return <String, dynamic>{}; } }).where((a) => a.isNotEmpty).toList();
      final backupAccounts = allAccounts.where((a) => (a['role']?.toString() == 'manager' && a['username']?.toString().trim().toLowerCase() == managerUsername) || (a['role']?.toString() == 'employee' && a['managerUsername']?.toString().trim().toLowerCase() == managerUsername && a['workspaceId']?.toString().trim() == workspaceId)).toList();
      if (!backupAccounts.any((a) => a['role']?.toString() == 'manager' && a['username']?.toString().trim().toLowerCase() == managerUsername && (a['recoveryCodeHash']?.toString().isNotEmpty ?? false))) { msg('أنشئ رمز استرداد الحساب أولاً من الزر المخصص في هذه الصفحة.'); return; }
      final payload = <String, dynamic>{
        'app': 'business_accounting_system',
        'formatVersion': 8,
        'accountUsername': authenticatedUsername.value,
        'accounts': backupAccounts,
        'createdAt': DateTime.now().toUtc().toIso8601String(),
        'data': {
          for (final key in data.keys)
            key: data[key]!
                .map((row) => Map<String, dynamic>.from(row))
                .toList(),
        },
        'settings': Map<String, dynamic>.from(settings),
      };
      final canonicalPayload = jsonEncode(payload);
      final backup = <String, dynamic>{
        ...payload,
        'integritySha256': sha256
            .convert(utf8.encode(canonicalPayload))
            .toString(),
      };
      final bytes = Uint8List.fromList(
        utf8.encode(const JsonEncoder.withIndent('  ').convert(backup)),
      );

      final directory = await FilePicker.platform.getDirectoryPath(
        dialogTitle: 'اختر مجلد حفظ النسخة الاحتياطية',
      );
      if (directory == null || directory.trim().isEmpty) return;

      const baseName = 'business_accounting_backup';
      var fileName = '$baseName.json';
      var file = File('$directory/$fileName');
      var suffix = 1;
      while (await file.exists()) {
        fileName = '${baseName}_$suffix.json';
        file = File('$directory/$fileName');
        suffix++;
      }
      await file.writeAsBytes(bytes, flush: true);
      msg('تم حفظ النسخة الشاملة باسم $fileName');
    } catch (e) {
      msg('تعذر إنشاء النسخة الاحتياطية: $e');
    }
  }

  Future<void> restoreData() async {
    if (authenticatedRole.value != 'manager') {
      msg('استعادة النسخ الاحتياطية متاحة للمدير فقط');
      return;
    }
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
        withData: true,
      );
      if (result == null || result.files.single.bytes == null) return;

      final decoded = jsonDecode(utf8.decode(result.files.single.bytes!));
      if (decoded is! Map ||
          decoded['app'] != 'business_accounting_system' ||
          decoded['data'] is! Map) {
        msg('الملف ليس نسخة احتياطية صالحة لهذا التطبيق');
        return;
      }

      final version = decoded['formatVersion'] is int
          ? decoded['formatVersion'] as int
          : (decoded['version'] is int ? decoded['version'] as int : 0);
      if (version < 5 || version > 8) {
        msg('إصدار ملف النسخة الاحتياطية غير مدعوم');
        return;
      }

      // تحقق من سلامة الملف قبل إظهار تأكيد الاستبدال أو لمس البيانات الحالية.
      if (version >= 6) {
        final suppliedDigest = decoded['integritySha256']?.toString() ?? '';
        final payload = Map<String, dynamic>.from(decoded)
          ..remove('integritySha256');
        final actualDigest = sha256
            .convert(utf8.encode(jsonEncode(payload)))
            .toString();
        if (suppliedDigest.isEmpty || suppliedDigest != actualDigest) {
          msg('فشل التحقق من سلامة النسخة الاحتياطية؛ لم تتغير بياناتك');
          return;
        }
      }

      final restored = Map<String, dynamic>.from(decoded['data'] as Map);
      if (restored.containsKey('recipes') ||
          restored.containsKey('productions')) {
        msg(
          'هذه النسخة الاحتياطية تحتوي أقساماً من التطبيق السابق ولا يمكن استيرادها إلى النظام العام الفارغ.',
        );
        return;
      }
      final validatedData = <String, List<Map<String, dynamic>>>{};
      for (final key in data.keys) {
        final value = restored[key];
        if (value == null) {
          // النسخ الأقدم قد لا تحتوي مجموعات أضيفت لاحقاً؛ لا نمسح بيانات
          // هذه المجموعات الموجودة على الجهاز لمجرد غيابها عن ملف قديم.
          validatedData[key] = data[key]!
              .map((row) => Map<String, dynamic>.from(row))
              .toList();
        } else if (value is List && value.every((row) => row is Map)) {
          validatedData[key] = value
              .map((row) => Map<String, dynamic>.from(row as Map))
              .toList();
        } else {
          msg('النسخة الاحتياطية تحتوي بيانات غير صالحة في القسم: $key');
          return;
        }
      }

      // تُستعاد الأقسام المحاسبية المعروفة فقط، وتُوحّد التصنيفات القديمة إلى تصنيفات عامة.
      for (final section in [
        'items',
        'purchases',
        'sales',
        'stockIssues',
        'stockAdjustments',
      ]) {
        for (final row in validatedData[section]!) {
          if (row.containsKey('type')) row['type'] = normalizeType(row['type']);
        }
      }

      final restoredSettings = decoded['settings'];
      if (restoredSettings != null && restoredSettings is! Map) {
        msg('إعدادات النسخة الاحتياطية غير صالحة؛ لم تتغير بياناتك');
        return;
      }
      final validatedSettings = restoredSettings is Map
          ? {...defaultSettings(), ...Map<String, dynamic>.from(restoredSettings)}
          : defaultSettings();
      final backupAccounts = decoded['accounts'] is List
          ? (decoded['accounts'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      final currentManager = await _currentLoginAccount();
      final currentUsername = authenticatedUsername.value.trim().toLowerCase();
      final currentWorkspace = currentManager['workspaceId']?.toString().trim() ?? '';
      final backupManager = backupAccounts.where((a) => a['role']?.toString() == 'manager' && a['username']?.toString().trim().toLowerCase() == currentUsername).toList();
      if (version >= 8 && (decoded['accountUsername']?.toString().trim().toLowerCase() != currentUsername || backupManager.length != 1 || backupManager.first['workspaceId']?.toString().trim() != currentWorkspace)) {
        msg('هذه النسخة لا تخص حساب المدير ومساحة العمل المسجلين حالياً.');
        return;
      }

      final confirm = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('تأكيد الاستعادة الشاملة'),
          content: const Text(
            'سيتم استبدال السجلات والإعدادات الحالية. وفي النسخ الحديثة ستُحدّث حسابات المدير والموظفين التابعين لمساحة العمل نفسها فقط. لن تُمس حسابات المديرين الآخرين أو ترخيص الجهاز أو مدة التجربة. هل تريد المتابعة؟',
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

      // احتفظ بنسخة من الحالة الحالية للرجوع إليها إذا فشلت أي كتابة.
      final previousData = <String, List<Map<String, dynamic>>>{
        for (final key in data.keys)
          key: data[key]!.map((row) => Map<String, dynamic>.from(row)).toList(),
      };
      final previousSettings = Map<String, dynamic>.from(settings);
      final prefs = await SharedPreferences.getInstance();

      // كل التحقق اكتمل قبل الكتابة. إذا فشلت عملية الحفظ نعيد الحالة
      // داخل الذاكرة والتخزين المحلي قدر الإمكان بدلاً من ترك استعادة جزئية.
      try {
        for (final key in data.keys) {
          data[key] = validatedData[key]!;
        }
        settings = validatedSettings;
        _appendAudit(
          'استعادة نسخة احتياطية',
          'backup',
          details: {
            'formatVersion': version,
            'createdAt': decoded['createdAt']?.toString(),
          },
        );
        await saveData();
        if (version >= 8) {
          final latestAccounts = (prefs.getStringList(_accountsStorageKey) ?? <String>[]).map((raw) {
            try { return Map<String, dynamic>.from(jsonDecode(raw) as Map); } catch (_) { return <String, dynamic>{}; }
          }).where((a) => a.isNotEmpty).toList();
          final importedAccounts = backupAccounts.where((a) =>
            (a['role']?.toString() == 'manager' && a['username']?.toString().trim().toLowerCase() == currentUsername) ||
            (a['role']?.toString() == 'employee' && a['managerUsername']?.toString().trim().toLowerCase() == currentUsername && a['workspaceId']?.toString().trim() == currentWorkspace)
          ).toList();
          latestAccounts.removeWhere((a) => importedAccounts.any((incoming) {
            final sameUsername = a['username']?.toString().trim().toLowerCase() == incoming['username']?.toString().trim().toLowerCase();
            if (!sameUsername) return false;
            if (incoming['role']?.toString() == 'manager') return a['role']?.toString() == 'manager' && a['workspaceId']?.toString().trim() == currentWorkspace;
            return a['role']?.toString() == 'employee' && a['managerUsername']?.toString().trim().toLowerCase() == currentUsername && a['workspaceId']?.toString().trim() == currentWorkspace;
          }));
          latestAccounts.addAll(importedAccounts);
          await prefs.setStringList(_accountsStorageKey, latestAccounts.map(jsonEncode).toList());
        }
      } catch (writeError) {
        for (final key in data.keys) {
          data[key] = previousData[key]!;
        }
        settings = previousSettings;
        for (final key in data.keys) {
          await prefs.setString(
            _accountScopedStorageKey(key),
            jsonEncode(previousData[key]),
          );
        }
        await prefs.setString(
          _accountScopedStorageKey('app_settings'),
          jsonEncode(previousSettings),
        );
        rethrow;
      }
      if (mounted) {
        setState(() {});
        msg(version >= 8 ? 'تمت استعادة البيانات والإعدادات وحسابات مساحة العمل الحالية.' : 'تمت استعادة بيانات الحساب الحالي وإعداداته فقط.');
      }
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
          backgroundColor: const Color(0xFFB89550).withValues(alpha: .15),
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
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
      ),
    );
  }

  Widget homePage() {
    final todayDate = dateOnly(DateTime.now());
    final salesToday = periodSum('sales', 'total', todayDate, todayDate);
    final purchasesToday = periodSum(
      'purchases',
      'total',
      todayDate,
      todayDate,
    );
    final expensesToday = periodSum('expenses', 'amount', todayDate, todayDate);
    final receivedToday = invoicePaidSum('sales', todayDate, todayDate);
    final paidPurchasesToday = invoicePaidSum(
      'purchases',
      todayDate,
      todayDate,
    );
    final paidExpensesToday = data['expenses']!
        .where((row) {
          final d = rowDate(row);
          return d != null &&
              dateOnly(d) == todayDate &&
              row['payment'] != 'آجل' &&
              row['payment'] != 'داخلي';
        })
        .fold<double>(0, (sum, row) => sum + n(row['amount']));

    Widget metric(String title, double value, IconData icon) => Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: const Color(0xFFB89550)),
              const SizedBox(height: 7),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 7),
              Text(
                money(value),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
              ),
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
              Text(
                (settings['storeName'] ?? 'اسم النشاط التجاري').toString(),
                style: const TextStyle(
                  color: Color(0xFFD8BC7B),
                  fontSize: 25,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'إدارة النشاط التجاري والحسابات والمخزون',
                style: TextStyle(color: Colors.white70),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: addSale,
              icon: const Icon(Icons.add_shopping_cart),
              label: const Text('إنشاء فاتورة بيع'),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            metric('مجموع مبيعات اليوم', salesToday, Icons.point_of_sale),
            metric('المقبوض فعلياً', receivedToday, Icons.payments),
          ],
        ),
        Row(
          children: [
            metric('مجموع مشتريات اليوم', purchasesToday, Icons.shopping_cart),
            metric('المدفوع فعلياً', paidPurchasesToday, Icons.price_check),
          ],
        ),
        Row(
          children: [
            metric('مجموع مصاريف اليوم', expensesToday, Icons.money_off),
            metric(
              'المدفوع فعلياً',
              paidExpensesToday,
              Icons.account_balance_wallet,
            ),
          ],
        ),
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 12),
            child: Column(
              children: [
                const Text(
                  'رصيد الصندوق',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Text(
                  money(cashBalance),
                  style: const TextStyle(
                    fontSize: 25,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFFB89550),
                  ),
                ),
              ],
            ),
          ),
        ),
        summary('عدد أصناف المخزن', '${stockItems.length}', Icons.inventory_2),
      ],
    );
  }

  // ---------------- تفاصيل السجلات ----------------

  String fieldLabel(String key) {
    const labels = <String, String>{
      'type': 'التصنيف',
      'quantity': 'الكمية',
      'unit': 'الوحدة',
      'price': 'سعر الوحدة',
      'total': 'الإجمالي',
      'payment': 'طريقة الدفع',
      'date': 'التاريخ',
      'amount': 'المبلغ',
      'note': 'ملاحظات',
      'totalCost': 'الإجمالي',
      'unitCost': 'تكلفة الوحدة',
      'purchasePrice': 'سعر الشراء الافتراضي',
      'salePrice': 'سعر البيع الافتراضي',
      'minStock': 'الحد الأدنى للمخزون',
      'baseOutput': 'كمية الناتج المرجعية',
      'name': 'الاسم',
      'supplier': 'المورد',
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

  Future<void> showRecordDetails(String key, Map<String, dynamic> row) async {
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

    addLine('الاسم', row['name']);
    addLine('التصنيف', row['type'], 'type');
    addLine('الكمية', row['quantity']);
    addLine('الوحدة', row['unit']);
    addLine('سعر الوحدة', row['price'], 'price');
    addLine('الإجمالي', row['total'], 'total');
    addLine('طريقة الدفع', row['payment']);
    addLine('التاريخ', row['date']);
    addLine('الجهة', row['party'] ?? row['supplier']);
    addLine('الملاحظات', row['note']);
    addLine('أُدخل بواسطة', row['createdBy']);
    addLine(
      'صفة المستخدم',
      row['createdByRole'] == 'manager'
          ? 'مدير'
          : row['createdByRole'] == 'employee'
          ? 'موظف'
          : row['createdByRole'],
    );
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تفاصيل السجل'),
        content: SizedBox(
          width: 450,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: details),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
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
      grouped.putIfAbsent(
        groupKey,
        () => {
          'invoiceId': id,
          'invoiceNumber': row['invoiceNumber'],
          'party': row['party'],
          'payment': row['payment'],
          'paidAmount': row['paidAmount'],
          'balance': row['balance'],
          'previousBalance': row['previousBalance'],
          'discountAmount': row['discountAmount'],
          'netTotal': row['netTotal'],
          'invoiceTotal': row['invoiceTotal'],
          'date': row['date'],
          'createdAt': row['createdAt'],
          'rows': <Map<String, dynamic>>[],
          'firstIndex': index,
        },
      );
      (grouped[groupKey]!['rows'] as List<Map<String, dynamic>>).add(row);
    }
    return grouped.values.toList().reversed.toList();
  }

  Future<void> showInvoiceDetails(
    String keyName,
    Map<String, dynamic> invoice,
  ) async {
    final lines = invoice['rows'] as List<Map<String, dynamic>>;
    final total = lines.fold<double>(0, (sum, row) => sum + n(row['total']));
    final discount = n(invoice['discountAmount'] ?? (lines.isNotEmpty ? lines.first['discountAmount'] : 0)).clamp(0.0, total).toDouble();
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
                ...lines.map(
                  (row) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${row['name']} (${normalizeType(row['type'])})',
                    ),
                    subtitle: Text(
                      '${row['quantity']} ${row['unit'] ?? ''} × '
                      '${money(n(row['price']))}',
                    ),
                    trailing: Text(money(n(row['total']))),
                  ),
                ),
                const Divider(),
                if (discount > 0)
                  ListTile(contentPadding: EdgeInsets.zero, title: const Text('الحسم'), trailing: Text(money(discount))),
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
          if (keyName == 'sales') ...[
            OutlinedButton.icon(
              onPressed: () => printSalesInvoice(
                invoice,
              ),
              icon: const Icon(Icons.preview),
              label: const Text('تصدير'),
            ),
            if (settings['invoicePrintMethod'] == 'thermal')
              FilledButton.icon(
                onPressed: () => printSalesInvoiceDirect(invoice),
                icon: const Icon(Icons.print),
                label: const Text('طباعة'),
              )
            else
              FilledButton.icon(
                onPressed: () => printSalesInvoiceAndroid(invoice),
                icon: const Icon(Icons.print),
                label: const Text('طباعة'),
              ),
          ],
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('إغلاق'),
          ),
        ],
      ),
    );
  }

  // One reference layout (420 PDF points wide) drives every paper size.
  double _invoicePaperMarginMm(String paperSize) =>
      paperSize == '58' ? 4.0 : 6.0;

  double _invoicePaperScale(String paperSize) {
    if (paperSize == 'a4') return 1.0;
    if (paperSize == 'a5') {
      return ((PdfPageFormat.a5.width - (20 * PdfPageFormat.mm)) / 420)
          .clamp(0.1, 1.0)
          .toDouble();
    }
    final width = (paperSize == '58' ? 58.0 : 80.0) * PdfPageFormat.mm;
    final margin = _invoicePaperMarginMm(paperSize) * PdfPageFormat.mm;
    return ((width - (margin * 2)) / 420).clamp(0.1, 1.0).toDouble();
  }

  double _invoiceRollHeightMm(Map<String, dynamic> invoice, String paperSize) {
    final compact = paperSize == '58';
    final rows = (invoice['rows'] as List? ?? const []);
    final bodySettings = settings['invoicePrintBody'] is Map
        ? Map<String, dynamic>.from(settings['invoicePrintBody'] as Map)
        : <String, dynamic>{};
    final rowSpacing =
        ((bodySettings['rowSpacing'] as num?)?.toDouble() ?? 2.0)
            .clamp(0.0, 10.0)
            .toDouble();
    final baseHeight = 85.0 + rows.fold<double>(0, (sum, row) {
      final item = row is Map ? row : const <String, dynamic>{};
      final nameLength = (item['name'] ?? '').toString().length;
      return sum + 12.0 + (rowSpacing * 2) +
          (nameLength / (compact ? 16.0 : 25.0)).ceil() * 3.5;
    });
    // Roll height is a physical paper dimension; do not scale it with
    // typography or width, otherwise the receipt is split into short pages.
    return baseHeight;
  }

  Future<Uint8List> buildSalesInvoicePdf(
    Map<String, dynamic> invoice, {
    bool a4Pdf = false,
    String? paperSize,
  }) async {
    final rows = (invoice['rows'] as List).whereType<Map>().toList();
    final invoiceBodySettings = settings['invoicePrintBody'] is Map
        ? Map<String, dynamic>.from(settings['invoicePrintBody'] as Map)
        : <String, dynamic>{};
    final invoiceBodyRowSpacing = ((invoiceBodySettings['rowSpacing'] as num?)?.toDouble() ?? 2.0).clamp(0.0, 10.0).toDouble();
    final invoiceTotalsSpacing = ((invoiceBodySettings['totalsSpacing'] as num?)?.toDouble() ?? 2.0).clamp(0.0, 12.0).toDouble();
    final total = rows.fold<double>(0.0, (sum, row) => sum + n(row['total']));
    final discount = n(invoice['discountAmount'] ?? (rows.isNotEmpty ? rows.first['discountAmount'] : 0)).clamp(0.0, total).toDouble();
    final netTotal = (total - discount).clamp(0.0, double.infinity).toDouble();
    final id = invoice['invoiceId']?.toString();
    final debt = data['debts']!
        .where(
          (entry) =>
              id != null &&
              entry['invoiceId']?.toString() == id &&
              entry['direction'] == 'in',
        )
        .fold<double>(0.0, (sum, entry) => sum + n(entry['remaining']));
    final previous = invoice['previousBalance'] != null
        ? n(invoice['previousBalance'])
        : (partyBalance(invoice['party']?.toString() ?? '', 'in') - debt)
              .clamp(0.0, double.infinity)
              .toDouble();
    final hasInvoiceDebt =
        id != null &&
        data['debts']!.any(
          (entry) =>
              entry['invoiceId']?.toString() == id &&
              entry['direction'] == 'in',
        );
    final currentBalance = hasInvoiceDebt
        ? debt
        : (rows.isNotEmpty && rows.first['invoiceBalance'] != null
              ? n(rows.first['invoiceBalance'])
              : (rows.isNotEmpty && rows.first['balance'] != null
                    ? n(rows.first['balance'])
                    : (invoice['payment'] == 'آجل' ? netTotal : 0.0)));
    final paid = (netTotal - currentBalance)
        .clamp(0.0, double.infinity)
        .toDouble();
    final previousPaid = n(
      invoice['previousDebtPaidAmount'] ??
          (rows.isNotEmpty ? rows.first['previousDebtPaidAmount'] : 0),
    );
    final totalPaid = n(
      invoice['totalPaidAmount'] ??
          (rows.isNotEmpty ? rows.first['totalPaidAmount'] : null) ??
          (paid + previousPaid),
    );
    final remainingPrevious = (previous - previousPaid)
        .clamp(0.0, double.infinity)
        .toDouble();
    final totalRemaining = remainingPrevious + currentBalance;
    final doc = pw.Document();
    // A4 is the reference scale for invoice typography.
    final rawPaper = (paperSize ?? (a4Pdf ? 'a4' : (settings['invoicePaperSize']?.toString() ?? '80'))).trim().toLowerCase();
    final selectedPaper = const {'a4', 'a5', '58', '80'}.contains(rawPaper) ? rawPaper : '80';
    final paperWidthMm = selectedPaper == '58' ? 58.0 : 80.0;
    a4Pdf = selectedPaper == 'a4' || selectedPaper == 'a5';
    final thermalPaper = selectedPaper == '58' || selectedPaper == '80';
    final fontData = await rootBundle.load(
      thermalPaper
          ? 'assets/fonts/NotoNaskhArabicUI-Regular.ttf'
          : 'assets/fonts/NotoSansArabic-Regular.ttf',
    );
    final boldFontData = await rootBundle.load(
      thermalPaper
          ? 'assets/fonts/NotoNaskhArabicUI-Bold.ttf'
          : 'assets/fonts/NotoSansArabic-Bold.ttf',
    );
    final font = pw.Font.ttf(fontData);
    final boldFont = pw.Font.ttf(boldFontData);
    final paperWidth = paperWidthMm * PdfPageFormat.mm;
    // Thermal page dimensions are physical millimetres. Keep the existing
    // typography scale, but size the content to the real printable roll width.
    // Thermal receipts use a dedicated readable scale, distinct from A4/A5.
    // 58mm remains more compact than 80mm while retaining real roll dimensions.
    final paperScale = thermalPaper
        ? (selectedPaper == '58' ? 0.56 : 0.80)
        : _invoicePaperScale(selectedPaper);
    double scaledMetric(double value) => value * paperScale;
    final rollHeightMm = _invoiceRollHeightMm(invoice, selectedPaper);
    final margin = a4Pdf
        ? 24.0
        : _invoicePaperMarginMm(selectedPaper) * PdfPageFormat.mm;
    final layoutWidth = thermalPaper
        ? paperWidth - (margin * 2)
        : 420.0 * paperScale;
    final invoiceFonts = settings['invoiceFontSizes'] is Map ? Map<String, dynamic>.from(settings['invoiceFontSizes'] as Map) : <String, dynamic>{};
    double invoiceFont(String key, double fallback, double min, double max) => ((invoiceFonts[key] as num?)?.toDouble() ?? fallback).clamp(min, max).toDouble();
    double scaledInvoiceFont(String key, double fallback, double min, double max) => (invoiceFont(key, fallback, min, max) * paperScale).clamp(min * paperScale, max * paperScale).toDouble();
    final bodySize = scaledInvoiceFont('details', 8.5, 5.0, 22.0);
    final smallSize = scaledInvoiceFont('header', 8.5, 5.0, 20.0);
    final storeTitleSize = scaledInvoiceFont('storeTitle', 15.0, 6.0, 26.0);
    final tableSize = scaledInvoiceFont('table', 7.5, 4.8, 18.0);
    final totalsSize = scaledInvoiceFont('totals', 8.5, 5.0, 20.0);
    final headerConfigForScale = settings['invoicePrintHeader'] is Map ? Map<String, dynamic>.from(settings['invoicePrintHeader'] as Map) : <String, dynamic>{};
    final effectiveHeaderSpacing = (((headerConfigForScale['lineSpacing'] as num?)?.toDouble() ?? 2.0) * paperScale).clamp(0.0, 12.0).toDouble();
    final effectiveBodyRowSpacing = invoiceBodyRowSpacing * paperScale;
    final effectiveTotalsSpacing = invoiceTotalsSpacing * paperScale;
    final created =
        parseDate(invoice['createdAt']) ??
        parseDate(invoice['date']) ??
        DateTime.now();
    final dateText =
        '${created.year.toString().padLeft(4, '0')}-${created.month.toString().padLeft(2, '0')}-${created.day.toString().padLeft(2, '0')}';
    final timeText = invoice['createdAt'] == null
        ? '--:--'
        : '${created.hour.toString().padLeft(2, '0')}:${created.minute.toString().padLeft(2, '0')}';
    String invoiceTokenText(String template) => template
        .replaceAll(
          '{اسم النشاط التجاري}',
          (settings['storeName'] ?? 'اسم النشاط التجاري').toString(),
        )
        .replaceAll('{الهاتف}', (settings['storePhone'] ?? '').toString())
        .replaceAll('{العنوان}', (settings['storeAddress'] ?? '').toString())
        .replaceAll(
          '{السجل التجاري}',
          (settings['storeCommercialRegister'] ?? '').toString(),
        )
        .replaceAll(
          '{الرقم الضريبي}',
          (settings['storeTaxNumber'] ?? '').toString(),
        )
        .replaceAll(
          '{بيانات أخرى}',
          (settings['storeOtherDetails'] ?? '').toString(),
        )
        .replaceAll(
          '{رقم الفاتورة}',
          (invoice['invoiceNumber'] ?? '-').toString(),
        )
        .replaceAll('{التاريخ}', dateText)
        .replaceAll('{الوقت}', timeText)
        .replaceAll('{اسم الزبون}', (invoice['party'] ?? '-').toString());
    PdfColor invoiceConfigColor(dynamic value, PdfColor fallback) {
      try {
        final hex = value.toString().replaceAll('#', '').trim();
        final parsed = int.parse(hex, radix: 16);
        return PdfColor(
          ((parsed >> 16) & 255) / 255,
          ((parsed >> 8) & 255) / 255,
          (parsed & 255) / 255,
        );
      } catch (_) {
        return fallback;
      }
    }

    final invoiceBody = invoiceBodySettings;
    final invoiceBodyColor = invoiceConfigColor(invoiceBody['color'] ?? '#222222', PdfColors.grey900);
    final invoiceBodyBold = invoiceBody['bold'] == true;
    final invoiceHeader = settings['invoicePrintHeader'] is Map
        ? Map<String, dynamic>.from(settings['invoicePrintHeader'] as Map)
        : <String, dynamic>{};
    final invoiceHeaderText = invoiceTokenText(
      (invoiceHeader['content'] ??
              '{اسم النشاط التجاري}\nالعنوان: {العنوان}\nالهاتف: {الهاتف}\nالسجل التجاري: {السجل التجاري}\nالرقم الضريبي: {الرقم الضريبي}\n{بيانات أخرى}')
          .toString(),
    ).split('\n').where((line) => line.trim().isNotEmpty).join('\n');
    final invoiceHeaderSize = smallSize;
    final invoiceHeaderAlignment = (invoiceHeader['alignment'] ?? 'وسط')
        .toString();
    final invoiceHeaderColor = invoiceConfigColor(
      invoiceHeader['color'] ?? '#666666',
      PdfColors.grey700,
    );
    final invoiceHeaderBold = invoiceHeader['bold'] == true;
    final invoiceHeaderLineSpacing = effectiveHeaderSpacing;
    final ending = settings['invoicePrintEnding'] is Map
        ? Map<String, dynamic>.from(settings['invoicePrintEnding'] as Map)
        : <String, dynamic>{};
    final endingText = invoiceTokenText(
      (ending['content'] ?? 'شكراً لثقتكم بـ{اسم النشاط التجاري}').toString(),
    );
    final endingSize = scaledInvoiceFont('footer', (ending['fontSize'] as num?)?.toDouble() ?? 10.0, 5.0, 20.0);
    final endingAlignment = (ending['alignment'] ?? 'وسط').toString();
    final endingColor = invoiceConfigColor(
      ending['color'] ?? '#222222',
      PdfColors.grey900,
    );
    doc.addPage(
      pw.MultiPage(
        pageFormat: selectedPaper == 'a4'
            ? PdfPageFormat.a4
            : selectedPaper == 'a5'
            ? PdfPageFormat.a5
            : PdfPageFormat(
                paperWidth,
                rollHeightMm * PdfPageFormat.mm,
                marginAll: margin,
              ),
        theme: pw.ThemeData.withFont(base: font, bold: boldFont),
        maxPages: a4Pdf ? 20 : 1,
        build: (ctx) => [
          pw.Center(
            child: pw.Container(
              width: layoutWidth,
              child: pw.Directionality(
                textDirection: pw.TextDirection.rtl,
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: [
                    pw.Container(
                      width: layoutWidth,
                      alignment: invoiceHeaderAlignment == 'يمين'
                          ? pw.Alignment.centerRight
                          : invoiceHeaderAlignment == 'يسار'
                          ? pw.Alignment.centerLeft
                          : pw.Alignment.center,
                      child: pw.Column(
                        crossAxisAlignment: invoiceHeaderAlignment == 'يمين'
                            ? pw.CrossAxisAlignment.end
                            : invoiceHeaderAlignment == 'يسار'
                            ? pw.CrossAxisAlignment.start
                            : pw.CrossAxisAlignment.center,
                        children: invoiceHeaderText
                            .split('\n')
                            .asMap()
                            .entries
                            .map(
                              (entry) => pw.Padding(
                                padding: pw.EdgeInsets.only(
                                  bottom: entry.key == invoiceHeaderText.split('\n').length - 1
                                      ? 0
                                      : invoiceHeaderLineSpacing,
                                ),
                                child: pw.SizedBox(
                                  width: layoutWidth,
                                  child: pw.Text(
                                    entry.value,
                                    textAlign: invoiceHeaderAlignment == 'يمين'
                                        ? pw.TextAlign.right
                                        : invoiceHeaderAlignment == 'يسار'
                                        ? pw.TextAlign.left
                                        : pw.TextAlign.center,
                                    style: pw.TextStyle(
                                      font: invoiceHeaderBold ? boldFont : font,
                                      fontSize: entry.key == 0
                                          ? storeTitleSize
                                          : invoiceHeaderSize,
                                      fontWeight: invoiceHeaderBold
                                          ? pw.FontWeight.bold
                                          : pw.FontWeight.normal,
                                      color: invoiceHeaderColor,
                                    ),
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                    pw.Divider(thickness: scaledMetric(.7)),
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Expanded(
                          child: pw.Text(
                            'رقم الفاتورة: ${invoice['invoiceNumber'] ?? '-'}',
                            style: pw.TextStyle(
                              font: invoiceBodyBold ? boldFont : font,
                              fontSize: bodySize,
                              color: invoiceBodyColor,
                              fontWeight: invoiceBodyBold ? pw.FontWeight.bold : pw.FontWeight.normal,
                            ),
                          ),
                        ),
                        pw.Text(
                          '$dateText  $timeText',
                          style: pw.TextStyle(font: invoiceBodyBold ? boldFont : font, fontSize: bodySize, color: invoiceBodyColor, fontWeight: invoiceBodyBold ? pw.FontWeight.bold : pw.FontWeight.normal),
                        ),
                      ],
                    ),
                    pw.SizedBox(height: scaledMetric(3)),
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Expanded(
                          child: pw.Text(
                            'الزبون: ${invoice['party'] ?? '-'}',
                            style: pw.TextStyle(font: invoiceBodyBold ? boldFont : font, fontSize: bodySize, color: invoiceBodyColor, fontWeight: invoiceBodyBold ? pw.FontWeight.bold : pw.FontWeight.normal),
                          ),
                        ),
                        pw.Text(
                          'النوع: ${invoice['payment'] ?? 'نقدي'}',
                          style: pw.TextStyle(
                            font: invoiceBodyBold ? boldFont : font,
                            fontSize: bodySize,
                            color: invoiceBodyColor,
                            fontWeight: invoiceBodyBold ? pw.FontWeight.bold : pw.FontWeight.normal,
                          ),
                        ),
                      ],
                    ),
                    pw.Divider(thickness: scaledMetric(.7)),
                    pw.Table(
                      border: pw.TableBorder.all(
                        color: PdfColors.grey700,
                        width: scaledMetric(.45),
                      ),
                      // PDF Table lays out columns from left to right.
                      // Reverse the cells so the first Arabic column (مسلسل)
                      // appears at the right edge of the printed invoice.
                      columnWidths: {
                        0: const pw.FlexColumnWidth(1.25),
                        1: const pw.FlexColumnWidth(1.25),
                        2: const pw.FlexColumnWidth(0.8),
                        3: const pw.FlexColumnWidth(0.8),
                        4: const pw.FlexColumnWidth(2.2),
                        5: const pw.FlexColumnWidth(0.65),
                      },
                      children: [
                        pw.TableRow(
                          decoration: const pw.BoxDecoration(
                            color: PdfColor(.92, .92, .92),
                          ),
                          children:
                              [
                                    'القيمة',
                                    'سعر الوحدة',
                                    'الوحدة',
                                    'الكمية',
                                    'الصنف',
                                    'م',
                                  ]
                                  .map(
                                    (label) => pw.Padding(
                                      padding: pw.EdgeInsets.symmetric(horizontal: scaledMetric(2), vertical: effectiveBodyRowSpacing),
                                      child: pw.Text(
                                        label,
                                        textAlign: pw.TextAlign.center,
                                        style: pw.TextStyle(
                                          font: boldFont,
                                          fontSize: tableSize,
                                          color: invoiceBodyColor,
                                          fontWeight: pw.FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  )
                                  .toList(),
                        ),
                        ...rows.asMap().entries.map((entry) {
                          final i = entry.key;
                          final row = entry.value;
                          final values = [
                            money(n(row['total'])),
                            money(n(row['price'])),
                            (row['unit'] ?? '').toString(),
                            (row['quantity'] ?? '').toString(),
                            (row['name'] ?? 'صنف').toString(),
                            '${i + 1}',
                          ];
                          return pw.TableRow(
                            children: values
                                .map(
                                  (value) => pw.Padding(
                                    padding: pw.EdgeInsets.symmetric(horizontal: scaledMetric(2), vertical: effectiveBodyRowSpacing),
                                    child: pw.Text(
                                      value,
                                      textAlign: pw.TextAlign.center,
                                      style: pw.TextStyle(
                                        font: invoiceBodyBold ? boldFont : font,
                                        fontSize: tableSize,
                                        color: invoiceBodyColor,
                                        fontWeight: invoiceBodyBold ? pw.FontWeight.bold : pw.FontWeight.normal,
                                      ),
                                    ),
                                  ),
                                )
                                .toList(),
                          );
                        }),
                      ],
                    ),
                    pw.SizedBox(height: 3 * paperScale),
                    _receiptTotalPair(invoiceBodyBold ? boldFont : font, 'إجمالي الفاتورة', money(total), 'الحسم', money(discount), totalsSize, spacing: effectiveTotalsSpacing, boldFirst: invoiceBodyBold, boldSecond: invoiceBodyBold, color: invoiceBodyColor),
                    _receiptTotalPair(invoiceBodyBold ? boldFont : font, 'الإجمالي بعد الحسم', money(netTotal), 'رصيد سابق', money(previous), totalsSize, spacing: effectiveTotalsSpacing, boldFirst: invoiceBodyBold, boldSecond: invoiceBodyBold, color: invoiceBodyColor),
                    _receiptTotalPair(invoiceBodyBold ? boldFont : font, 'دفعة', money(totalPaid), 'باقي', money(totalRemaining), totalsSize, spacing: effectiveTotalsSpacing, boldFirst: invoiceBodyBold, boldSecond: invoiceBodyBold, color: invoiceBodyColor),
                    pw.Divider(thickness: scaledMetric(.7)),
                    pw.SizedBox(height: scaledMetric(5)),
                    pw.Container(
                      alignment: endingAlignment == 'يمين'
                          ? pw.Alignment.centerRight
                          : endingAlignment == 'يسار'
                          ? pw.Alignment.centerLeft
                          : pw.Alignment.center,
                      child: pw.Text(
                        endingText,
                        textAlign: endingAlignment == 'يمين'
                            ? pw.TextAlign.right
                            : endingAlignment == 'يسار'
                            ? pw.TextAlign.left
                            : pw.TextAlign.center,
                        style: pw.TextStyle(
                          font: font,
                          fontSize: endingSize,
                          color: endingColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return doc.save();
  }

  Future<void> printSalesInvoiceDirect(
    Map<String, dynamic> invoice, {
    String? paperSize,
  }) async {
    if (settings['invoicePrintMethod'] != 'thermal') {
      msg(
        'طريقة الطباعة المحددة هي عبر أندرويد. غيّر الطريقة إلى حرارية لاستخدام الطابعة المباشرة.',
      );
      return;
    }
    final connection = settings['invoicePrinterType']?.toString() ?? 'network';
    final address = settings['invoicePrinterAddress']?.toString().trim() ?? '';
    final paperSetting =
        paperSize ?? settings['invoicePaperSize']?.toString() ?? '';
    final paperWidth = paperSetting == '58' || paperSetting == '80'
        ? paperSetting
        : '80';
    final manager = PrinterManager.instance;
    final printerType = switch (connection) {
      'bluetooth' => PrinterType.bluetooth,
      'usb' => PrinterType.usb,
      _ => PrinterType.network,
    };

    try {
      if (connection != 'usb' && address.isEmpty) {
        msg('الرجاء الاتصال بالطابعة الحرارية ثم المحاولة مرة أخرى.');
        return;
      }

      bool connected;
      switch (connection) {
        case 'bluetooth':
          connected = await manager.connect(
            type: printerType,
            model: BluetoothPrinterInput(
              name: settings['invoicePrinterName']?.toString(),
              address: address,
              isBle: false,
              autoConnect: true,
            ),
          );
          break;
        case 'usb':
          connected = await manager.connect(
            type: printerType,
            model: UsbPrinterInput(
              name: settings['invoicePrinterName']?.toString(),
              vendorId: settings['invoicePrinterVendorId']?.toString(),
              productId: settings['invoicePrinterProductId']?.toString(),
            ),
          );
          break;
        default:
          final port =
              int.tryParse(
                settings['invoicePrinterPort']?.toString() ?? '9100',
              ) ??
              9100;
          connected = await manager.connect(
            type: printerType,
            model: TcpPrinterInput(ipAddress: address, port: port),
          );
      }
      if (!connected) {
        msg('الرجاء الاتصال بالطابعة الحرارية ثم المحاولة مرة أخرى.');
        return;
      }

      // لا نجهّز صورة الفاتورة إلا بعد نجاح الاتصال لتجنب استهلاك الموارد عند انقطاع الطابعة.
      // Render the existing Arabic PDF as an image to preserve shaping and RTL.
      final pdfBytes = await buildSalesInvoicePdf(
        invoice,
        paperSize: paperWidth,
      );
      final profile = await CapabilityProfile.load();
      final generator = Generator(
        paperWidth == '58' ? PaperSize.mm58 : PaperSize.mm80,
        profile,
      );
      final printBytes = <int>[];
      final dpi = paperWidth == '58' ? 168.0 : 183.0;
      var pageCount = 0;
      await for (final page in Printing.raster(pdfBytes, dpi: dpi)) {
        printBytes.addAll(
          generator.imageRaster(page.asImage(), align: PosAlign.center),
        );
        printBytes.addAll(generator.feed(1));
        pageCount++;
      }
      if (pageCount == 0 || printBytes.isEmpty) {
        throw Exception('تعذر تحويل الفاتورة إلى صورة للطباعة.');
      }
      printBytes.addAll(generator.feed(2));
      printBytes.addAll(generator.cut());

      // Android Bluetooth printers may finish connecting asynchronously.
      if (printerType == PrinterType.bluetooth) {
        await Future<void>.delayed(const Duration(milliseconds: 1000));
      }
      final sent = await manager.send(type: printerType, bytes: printBytes);
      if (!sent) {
        throw Exception(
          'اتصل التطبيق بالطابعة لكن تعذر إرسال بيانات الفاتورة.',
        );
      }
      await manager.disconnect(type: printerType);
      msg('تم إرسال الفاتورة إلى الطابعة الحرارية');
    } catch (error) {
      try {
        await manager.disconnect(type: printerType);
      } catch (_) {}
      msg('تعذرت الطباعة الحرارية: $error');
    }
  }

  PdfPageFormat invoiceAndroidPageFormat(
    String paperSize,
    Map<String, dynamic> invoice,
  ) {
    if (paperSize == 'a4') return PdfPageFormat.a4;
    if (paperSize == 'a5') return PdfPageFormat.a5;

    final compact = paperSize == '58';
    final rollHeightMm = _invoiceRollHeightMm(invoice, paperSize);
    final margin = _invoicePaperMarginMm(paperSize) * PdfPageFormat.mm;
    return PdfPageFormat(
      (compact ? 58.0 : 80.0) * PdfPageFormat.mm,
      rollHeightMm * PdfPageFormat.mm,
      marginAll: margin,
    );
  }

  Future<void> printSalesInvoiceAndroid(
    Map<String, dynamic> invoice, {
    String? paperSize,
  }) async {
    var selectedPaper =
        paperSize ??
        settings['invoicePaperSize']?.toString() ??
        'a5';
    if (!['a4', 'a5', '58', '80'].contains(selectedPaper)) {
      selectedPaper = 'a5';
    }

    try {
      await Printing.layoutPdf(
        name: 'invoice_${invoice['invoiceNumber'] ?? ''}.pdf',
        format: invoiceAndroidPageFormat(selectedPaper, invoice),
        // Keep the paper size selected in the app as the source of truth.
        // Re-layout from the Android dialog could silently replace it.
        dynamicLayout: false,
        onLayout: (_) async =>
            buildSalesInvoicePdf(invoice, paperSize: selectedPaper),
      );
    } catch (error) {
      msg('تعذرت الطباعة عبر أندرويد: $error');
    }
  }

  Future<void> printSalesInvoice(
    Map<String, dynamic> invoice, {
    bool a4Pdf = false,
  }) async {
    var selectedPaper = a4Pdf
        ? 'a4'
        : (settings['invoicePaperSize']?.toString() ?? '80');
    if (!['a4', 'a5', '58', '80'].contains(selectedPaper)) {
      selectedPaper = '80';
    }

    PdfPageFormat formatFor(String size) =>
        invoiceAndroidPageFormat(size, invoice);

    String paperFor(PdfPageFormat format) {
      if ((format.width - PdfPageFormat.a4.width).abs() < 2) return 'a4';
      if ((format.width - PdfPageFormat.a5.width).abs() < 2) return 'a5';
      return format.width < 65 * PdfPageFormat.mm ? '58' : '80';
    }

    final invoiceName = 'invoice_${invoice['invoiceNumber'] ?? ''}.pdf';
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (previewContext) => StatefulBuilder(
          builder: (context, setPreviewState) => Scaffold(
            backgroundColor: const Color(0xFFE5E5E5),
            appBar: AppBar(
              backgroundColor: const Color(0xFF171717),
              foregroundColor: Colors.white,
              title: const Text('معاينة وتصدير الفاتورة'),
              centerTitle: true,
            ),
            body: SafeArea(
              bottom: true,
              child: PdfPreview(
                key: ValueKey(selectedPaper),
                initialPageFormat: formatFor(selectedPaper),
                pageFormats: {
                  'A4': PdfPageFormat.a4,
                  'A5': PdfPageFormat.a5,
                  '58 mm': formatFor('58'),
                  '80 mm': formatFor('80'),
                },
                build: (_) =>
                    buildSalesInvoicePdf(invoice, paperSize: selectedPaper),
                allowPrinting: false,
                allowSharing: true,
                canChangeOrientation: true,
                canChangePageFormat: true,
                canDebug: false,
                // PdfPreview otherwise expands narrow rolls to the full screen width.
                maxPageWidth: selectedPaper == '58'
                    ? 180
                    : selectedPaper == '80'
                    ? 250
                    : 620,
                previewPageMargin: const EdgeInsets.all(14),
                padding: const EdgeInsets.fromLTRB(12, 14, 12, 18),
                scrollViewDecoration: const BoxDecoration(
                  color: Color(0xFFE5E5E5),
                ),
                pdfPreviewPageDecoration: const BoxDecoration(
                  color: Colors.white,
                  boxShadow: [
                    BoxShadow(
                      color: Color(0x22000000),
                      blurRadius: 5,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                onPageFormatChanged: (format) {
                  final nextPaper = paperFor(format);
                  if (nextPaper != selectedPaper) {
                    setPreviewState(() => selectedPaper = nextPaper);
                  }
                },
                pdfFileName: invoiceName,
                actionBarTheme: const PdfActionBarTheme(
                  backgroundColor: Color(0xFF805B08),
                  iconColor: Colors.white,
                  height: 64,
                  elevation: 0,
                  alignment: WrapAlignment.spaceAround,
                ),
                actions: [
                  IconButton(
                    tooltip: 'حفظ PDF',
                    icon: const Icon(Icons.save_alt),
                    onPressed: () async {
                      try {
                        final bytes = await buildSalesInvoicePdf(
                          invoice,
                          paperSize: selectedPaper,
                        );
                        await FilePicker.platform.saveFile(
                          dialogTitle: 'حفظ الفاتورة PDF',
                          fileName: invoiceName,
                          bytes: bytes,
                          type: FileType.custom,
                          allowedExtensions: const ['pdf'],
                        );
                      } catch (error) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('تعذر حفظ PDF: $error')),
                          );
                        }
                      }
                    },
                  ),
                  IconButton(
                    tooltip: settings['invoicePrintMethod'] == 'thermal'
                        ? 'طباعة مباشرة'
                        : 'طباعة عبر أندرويد',
                    icon: const Icon(Icons.print),
                    onPressed: () async {
                      if (settings['invoicePrintMethod'] == 'thermal') {
                        await printSalesInvoiceDirect(
                          invoice,
                          paperSize: selectedPaper,
                        );
                        return;
                      }
                      await printSalesInvoiceAndroid(
                        invoice,
                        paperSize: selectedPaper,
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // Pass the selected regular/bold font explicitly because PDF TextStyle.font overrides theme weight selection.
  pw.Widget _receiptTotalPair(pw.Font font, String firstLabel, String firstValue, String secondLabel, String secondValue, double size, {double spacing = 2, bool boldFirst = false, bool boldSecond = false, PdfColor? color}) {
    pw.Widget cell(String label, String value, bool bold) => pw.Expanded(child: pw.Text('$label: $value', maxLines: 1, style: pw.TextStyle(font: font, fontSize: size, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal, color: color ?? PdfColors.grey900)));
    return pw.Padding(padding: pw.EdgeInsets.symmetric(vertical: spacing / 2), child: pw.Row(children: [cell(firstLabel, firstValue, boldFirst), pw.SizedBox(width: 4), cell(secondLabel, secondValue, boldSecond)]));
  }

  Future<void> editInvoiceGroup(
    String keyName,
    Map<String, dynamic> invoice,
  ) async {
    final requiredPage = keyName == 'sales' ? 6 : 1;
    if (!hasPagePermission(requiredPage)) {
      msg('ليس لديك صلاحية لتنفيذ هذه العملية');
      return;
    }
    final sale = keyName == 'sales';
    final invoiceRowsForEdit = (invoice['rows'] as List?) ?? const [];
    final priorDebtPaidForInvoice = n(
      invoice['previousDebtPaidAmount'] ??
          (invoiceRowsForEdit.isNotEmpty &&
                  invoiceRowsForEdit.first is Map
              ? invoiceRowsForEdit.first['previousDebtPaidAmount']
              : 0),
    );
    if (sale && priorDebtPaidForInvoice > 0.000001) {
      msg('لا يمكن تعديل هذه الفاتورة حالياً لأنها تضمنت تحصيل جزء من رصيد سابق، حتى لا يتأثر سجل تسديد الديون.');
      return;
    }
    final invoiceId = invoice['invoiceId']?.toString();
    if (invoiceId == null || invoiceId.isEmpty) {
      msg(
        'هذه فاتورة قديمة لا تملك رقم ربط داخلياً، لذلك لا يمكن تعديلها بأمان.',
      );
      return;
    }

    final oldRows = (invoice['rows'] as List)
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final items = availableItemsForInvoice(sale: sale);
    for (final row in oldRows) {
      final exists = items.any(
        (item) =>
            item['name'] == row['name'] &&
            normalizeType(item['type']) == normalizeType(row['type']),
      );
      if (!exists) {
        items.add({
          'name': row['name'],
          'type': normalizeType(row['type']),
          'unit': row['baseUnit'] ?? row['unit'] ?? defaultUnit,
        });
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

    if (!sale) {
      final oldPurchased = <String, double>{};
      final newPurchased = <String, double>{};
      for (final row in oldRows) {
        final type = normalizeType(row['type']);
        final key = '${row['name']}|$type';
        final quantity = row.containsKey('baseQuantity')
            ? n(row['baseQuantity'])
            : n(row['quantity']);
        oldPurchased[key] = (oldPurchased[key] ?? 0) + quantity;
      }
      for (final line in lines) {
        final type = normalizeType(line['type']);
        final key = '${line['name']}|$type';
        final quantity = line.containsKey('baseQuantity')
            ? n(line['baseQuantity'])
            : n(line['quantity']);
        newPurchased[key] = (newPurchased[key] ?? 0) + quantity;
      }
      for (final key in {...oldPurchased.keys, ...newPurchased.keys}) {
        final parts = key.split('|');
        final resultingStock =
            stock(parts[0], parts[1]) -
            (oldPurchased[key] ?? 0) +
            (newPurchased[key] ?? 0);
        if (resultingStock < -0.0000001) {
          msg(
            'لا يمكن تقليل مشتريات ${parts[0]} إلى هذه الكمية؛ فذلك يجعل المخزون أقل من الكمية المستخدمة حالياً.',
          );
          return;
        }
      }
    }

    if (sale) {
      final oldSold = <String, double>{};
      for (final row in oldRows) {
        final key = '${row['name']}|${normalizeType(row['type'])}';
        oldSold[key] =
            (oldSold[key] ?? 0) +
            (row.containsKey('baseQuantity')
                ? n(row['baseQuantity'])
                : n(row['quantity']));
      }
      final newSold = <String, double>{};
      for (final line in lines) {
        final key = '${line['name']}|${normalizeType(line['type'])}';
        newSold[key] =
            (newSold[key] ?? 0) +
            (line.containsKey('baseQuantity')
                ? n(line['baseQuantity'])
                : n(line['quantity']));
      }
      for (final entry in newSold.entries) {
        final parts = entry.key.split('|');
        final available = stock(parts[0], parts[1]) + (oldSold[entry.key] ?? 0);
        if (entry.value > available + 0.0000001) {
          msg(
            'الكمية غير كافية من ${parts[0]}. المتوفر بعد احتساب الفاتورة الحالية: ${available.toStringAsFixed(2)}',
          );
          return;
        }
      }
    }

    final party = (edited['party'] ?? '').toString().trim().isEmpty
        ? (sale ? 'زبون نقدي' : 'مورد عام')
        : edited['party'].toString().trim();
    final total = lines.fold<double>(0, (sum, row) => sum + n(row['total']));
    final discountAmount = sale ? n(edited['discountAmount']).clamp(0.0, total).toDouble() : 0.0;
    final netTotal = total - discountAmount;
    final paidAmount = (sale && party == 'زبون نقدي')
        ? netTotal
        : n(edited['paidAmount']).clamp(0.0, netTotal).toDouble();
    final payment = paidAmount >= netTotal - 0.000001 ? 'نقدي' : 'آجل';
    final oldDebtIndex = data['debts']!.indexWhere(
      (debt) => debt['invoiceId']?.toString() == invoiceId,
    );
    final oldDebt = oldDebtIndex >= 0 ? data['debts']![oldDebtIndex] : null;
    final oldDebtAmount = oldDebt == null ? 0.0 : n(oldDebt['amount']);
    final oldDebtRemaining = oldDebt == null ? 0.0 : n(oldDebt['remaining']);
    final oldInvoiceTotal = oldRows.fold<double>(
      0,
      (sum, row) => sum + n(row['total']),
    );
    final storedOldPaid = invoice['paidAmount'];
    final oldRecordedPaid = oldRows.isEmpty
        ? 0.0
        : (storedOldPaid != null && n(storedOldPaid) > 0
              ? n(storedOldPaid)
              : (invoice['payment'] == 'آجل' ? 0.0 : oldInvoiceTotal));
    if (!sale && paidAmount > oldRecordedPaid + cashBalance + 0.000001) {
      msg(
        'رصيد الصندوق غير كافٍ. المتاح بعد عكس دفعة الفاتورة السابقة: ${money(cashBalance + oldRecordedPaid)}، والمطلوب: ${money(paidAmount)}',
      );
      return;
    }
    final priorDebtPayments = oldDebt == null
        ? 0.0
        : (oldDebtAmount - oldDebtRemaining - oldRecordedPaid).clamp(
            0.0,
            double.infinity,
          );
    final alreadyPaid = priorDebtPayments + paidAmount;
    final oldParty = invoice['party']?.toString() ?? '';
    final oldPayment = invoice['payment']?.toString() ?? 'نقدي';

    // لا ننقل ديناً سُدد جزء منه إلى عميل/مورد آخر أو إلى فاتورة نقدية؛
    // فدفعات الديون القديمة لا ترتبط بسطر فاتورة مستقل في بنية التخزين الحالية.
    if (oldDebt != null &&
        alreadyPaid > 0.000001 &&
        (party != oldParty || payment != oldPayment || payment != 'آجل')) {
      msg(
        'لا يمكن تغيير العميل/المورد أو طريقة الدفع لهذه الفاتورة لأن جزءاً من دينها تم تسديده.',
      );
      return;
    }
    if (oldDebt != null && alreadyPaid > netTotal + 0.000001) {
      msg('إجمالي الفاتورة الجديد أقل من المبلغ الذي تم تسديده من دينها.');
      return;
    }

    final invoiceNumber = invoice['invoiceNumber'];
    final oldDebtSnapshot = oldDebt == null
        ? null
        : Map<String, dynamic>.from(oldDebt);
    final updatedRows = lines
        .map(
          (line) => <String, dynamic>{
            ...line,
            'payment': payment,
            'paidAmount': paidAmount,
            'balance': oldDebt != null
                ? (netTotal - alreadyPaid).clamp(0.0, double.infinity)
                : netTotal - paidAmount,
            'discountAmount': discountAmount,
            'netTotal': netTotal,
            'previousBalance':
                invoice['previousBalance'] ??
                (sale ? partyBalance(party, 'in') : 0),
            'party': party,
            'date': edited['date'],
            'createdAt':
                invoice['createdAt'] ?? DateTime.now().toIso8601String(),
            'invoiceId': invoiceId,
            'invoiceNumber': invoiceNumber,
            'invoiceTotal': total,
          },
        )
        .toList();

    setState(() {
      data[keyName]!.removeWhere(
        (row) => row['invoiceId']?.toString() == invoiceId,
      );
      data[keyName]!.addAll(updatedRows);

      if (paidAmount < netTotal - 0.000001) {
        if (oldDebt != null) {
          oldDebt['party'] = party;
          oldDebt['direction'] = sale ? 'in' : 'out';
          oldDebt['amount'] = netTotal;
          oldDebt['remaining'] = (netTotal - alreadyPaid).clamp(
            0.0,
            double.infinity,
          );
          oldDebt['date'] = edited['date'];
          oldDebt['invoiceNumber'] = invoiceNumber;
          oldDebt['note'] =
              '${sale ? 'فاتورة مبيعات' : 'فاتورة مشتريات'} رقم $invoiceNumber';
        } else {
          data['debts']!.add({
            'direction': sale ? 'in' : 'out',
            'party': party,
            'amount': netTotal,
            'remaining': netTotal - paidAmount,
            'invoiceId': invoiceId,
            'invoiceNumber': invoiceNumber,
            'note':
                '${sale ? 'فاتورة مبيعات' : 'فاتورة مشتريات'} رقم $invoiceNumber',
            'date': edited['date'],
          });
        }
      } else if (oldDebt != null) {
        data['debts']!.removeWhere(
          (debt) => debt['invoiceId']?.toString() == invoiceId,
        );
      }
    });
    _appendAudit(
      'تعديل فاتورة',
      keyName,
      recordId: invoiceId,
      details: {
        'invoiceNumber': invoiceNumber,
        'rowCount': updatedRows.length,
        'linkedDebtBefore': oldDebtSnapshot,
        'linkedDebtAfter': data['debts']!
            .where((debt) => debt['invoiceId']?.toString() == invoiceId)
            .map((debt) => Map<String, dynamic>.from(debt))
            .toList(),
      },
    );
    await _queueSyncOperation(
      action: 'upsert',
      section: keyName,
      recordId: invoiceId,
      payload: {
        'invoiceId': invoiceId,
        'invoiceNumber': invoiceNumber,
        'rows': updatedRows,
        'date': edited['date'],
        'party': edited['party'],
      },
    );
    final updatedLinkedDebts = data['debts']!
        .where((debt) => debt['invoiceId']?.toString() == invoiceId)
        .toList();
    if (updatedLinkedDebts.isNotEmpty) {
      for (final linkedDebt in updatedLinkedDebts) {
        await _queueSyncOperation(
          action: 'upsert',
          section: 'debts',
          recordId: linkedDebt['id']?.toString() ?? 'debt:$invoiceId',
          payload: Map<String, dynamic>.from(linkedDebt),
        );
      }
    } else if (oldDebtSnapshot != null) {
      await _queueSyncOperation(
        action: 'delete',
        section: 'debts',
        recordId: oldDebtSnapshot['id']?.toString() ?? 'debt:$invoiceId',
        payload: {'deletedRecord': oldDebtSnapshot, 'invoiceId': invoiceId},
      );
    }
    await saveData();
    msg(
      'تم تعديل فاتورة ${sale ? 'المبيعات' : 'المشتريات'} رقم $invoiceNumber',
    );
  }

  Future<void> deleteInvoiceGroup(
    String keyName,
    Map<String, dynamic> invoice,
  ) async {
    final requiredPage = keyName == 'sales' ? 6 : 1;
    if (!hasPagePermission(requiredPage)) {
      msg('ليس لديك صلاحية لتنفيذ هذه العملية');
      return;
    }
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
    final deletedDebts = id == null || id.isEmpty
        ? <Map<String, dynamic>>[]
        : data['debts']!
              .where((row) => row['invoiceId']?.toString() == id)
              .map((row) => Map<String, dynamic>.from(row))
              .toList();
    if (id == null || id.isEmpty) {
      final index = invoice['firstIndex'] as int;
      if (index >= 0 && index < data[keyName]!.length) {
        data[keyName]!.removeAt(index);
      }
    } else {
      data[keyName]!.removeWhere((row) => row['invoiceId']?.toString() == id);
      data['debts']!.removeWhere((row) => row['invoiceId']?.toString() == id);
    }
    _appendAudit(
      'حذف فاتورة',
      keyName,
      recordId: id,
      details: {'invoiceNumber': invoice['invoiceNumber']},
    );
    await _queueSyncOperation(
      action: 'delete',
      section: keyName,
      recordId:
          id ??
          'legacy-${invoice['invoiceNumber'] ?? DateTime.now().microsecondsSinceEpoch}',
      payload: {'invoiceNumber': invoice['invoiceNumber'], 'invoiceId': id},
    );
    for (final removedDebt in deletedDebts) {
      await _queueSyncOperation(
        action: 'delete',
        section: 'debts',
        recordId:
            removedDebt['id']?.toString() ??
            'debt:${removedDebt['direction']}:${removedDebt['party']}:${removedDebt['date']}',
        payload: {'deletedRecord': removedDebt, 'invoiceId': id},
      );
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
    final hasDateFilter = ['purchases', 'sales', 'expenses'].contains(keyName);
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
              ? Center(
                  child: Text(
                    hasDateFilter && allRows.isNotEmpty
                        ? 'لا توجد سجلات ضمن الفترة المحددة'
                        : 'لا توجد سجلات حتى الآن',
                  ),
                )
              : keyName == 'purchases' || keyName == 'sales'
              ? ListView(
                  children: invoiceGroups(keyName)
                      .where(
                        (invoice) => _isWithinListRange(keyName, {
                          'date': invoice['date'],
                        }),
                      )
                      .map((invoice) {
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
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      tooltip: 'تعديل الفاتورة',
                                      icon: const Icon(
                                        Icons.edit_outlined,
                                        color: Color(0xFFB89550),
                                        size: 20,
                                      ),
                                      onPressed: () =>
                                          editInvoiceGroup(keyName, invoice),
                                    ),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      tooltip: 'حذف الفاتورة',
                                      icon: const Icon(
                                        Icons.delete_outline,
                                        color: Colors.red,
                                        size: 20,
                                      ),
                                      onPressed: () =>
                                          deleteInvoiceGroup(keyName, invoice),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      })
                      .toList(),
                )
              : ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, index) {
                    final row = rows[index];
                    final name =
                        row['name'] ??
                        row['party'] ??
                        row['type'] ??
                        'سجل ${index + 1}';
                    final details = fields
                        .where((f) => row[f] != null)
                        .map(
                          (f) => '${fieldLabel(f)}: ${displayValue(f, row[f])}',
                        )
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
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (keyName == 'items' || keyName == 'expenses')
                              IconButton(
                                tooltip: 'تعديل',
                                icon: const Icon(
                                  Icons.edit_outlined,
                                  color: Color(0xFFB89550),
                                ),
                                onPressed: () {
                                  if (keyName == 'items')
                                    editItem(row);
                                  else if (keyName == 'expenses')
                                    editExpense(row);
                                },
                              ),
                            IconButton(
                              tooltip: 'حذف',
                              icon: const Icon(
                                Icons.delete_outline,
                                color: Colors.red,
                              ),
                              onPressed: () => deleteRecord(
                                keyName,
                                data[keyName]!.indexOf(row),
                              ),
                            ),
                          ],
                        ),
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
    if (!hasPagePermission(10)) {
      msg('ليس لديك صلاحية لتنفيذ هذه العملية');
      return;
    }
    final candidates = stockItems;
    if (candidates.isEmpty) {
      msg('لا توجد أصناف أو مواد مسجلة لتسوية جردها');
      return;
    }
    final labels = candidates
        .map((item) => '${item['name']} — ${normalizeType(item['type'])}')
        .toList();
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
        FormInput(
          'current',
          'الرصيد الدفتري الحالي ($baseUnit)',
          initial: current.toStringAsFixed(3),
        ),
        FormInput('counted', 'الكمية الفعلية بعد العد', numeric: true),
        FormInput(
          'unit',
          'وحدة العد',
          options: availableUnits.map((u) => u['name'].toString()).toList(),
          initial: baseUnit,
        ),
        FormInput(
          'reason',
          'سبب التسوية',
          options: ['جرد فعلي', 'تصحيح خطأ سابق', 'تلف غير مسجل', 'سبب آخر'],
          initial: 'جرد فعلي',
        ),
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
    Map<String, dynamic>? linkedWasteExpense;
    setState(() {
      data['stockAdjustments']!.add(record);
      _appendAudit(
        'تسوية جرد',
        'stockAdjustments',
        recordId: record['adjustmentId']?.toString(),
        details: {
          'item': name,
          'type': type,
          'previousQuantity': current,
          'countedQuantity': countedBase,
          'delta': delta,
          'reason': selected['reason'] ?? 'جرد فعلي',
        },
      );
      // النقص الناتج عن تلف غير مسجل يعالج كمصروف داخلي غير نقدي، دون التأثير على الصندوق.
      if (delta < 0 && selected['reason'] == 'تلف غير مسجل') {
        linkedWasteExpense = <String, dynamic>{
          'expenseId': record['adjustmentId'],
          'name': 'هدر وتالف - $name',
          'amount': -delta * cost,
          'payment': 'داخلي',
          'supplier': '',
          'note': 'تسوية جرد: ${selected['note'] ?? ''}',
          'date': selected['date'] ?? today(),
          'isStockAdjustment': true,
        };
        data['expenses']!.add(linkedWasteExpense!);
        _appendAudit(
          'إضافة مصروف تلف مرتبط بتسوية جرد',
          'expenses',
          recordId: linkedWasteExpense!['expenseId']?.toString(),
          details: {
            'adjustmentId': record['adjustmentId'],
            'amount': linkedWasteExpense!['amount'],
          },
        );
      }
    });
    await _queueSyncOperation(
      action: 'upsert',
      section: 'stockAdjustments',
      recordId: record['adjustmentId'].toString(),
      payload: Map<String, dynamic>.from(record),
    );
    if (linkedWasteExpense != null) {
      await _queueSyncOperation(
        action: 'upsert',
        section: 'expenses',
        recordId: linkedWasteExpense!['expenseId'].toString(),
        payload: Map<String, dynamic>.from(linkedWasteExpense!),
      );
    }
    await saveData();
    msg(
      'تم تسجيل تسوية الجرد. الرصيد الجديد: ${countedBase.toStringAsFixed(3)} $baseUnit',
    );
  }

  Widget inventoryPage() {
    final allRows = stockItems;
    final totalItems = allRows.length;
    final outOfStockItems = allRows
        .where(
          (row) =>
              stock(row['name'].toString(), normalizeType(row['type'])) <=
              0.000001,
        )
        .length;
    final filteredRows =
        allRows.where((row) {
          final nameMatches = row['name'].toString().toLowerCase().contains(
            inventorySearchQuery.trim().toLowerCase(),
          );
          if (!nameMatches) return false;
          if (inventoryTypeFilter == 'الكل') return true;
          final normalized = normalizeType(row['type']);
          return normalized == inventoryTypeFilter;
        }).toList()..sort(
          (a, b) => a['name'].toString().compareTo(b['name'].toString()),
        );
    final filteredStockValue = filteredRows.fold<double>(0, (sum, row) {
      final name = row['name'].toString();
      final type = normalizeType(row['type']);
      final quantity = stock(name, type);
      return sum + quantity * latestPurchasePrice(name, type);
    });

    Widget metricCard({
      required String title,
      required String value,
      required IconData icon,
      required Color color,
    }) {
      final contentFlex = (value.length + (title.length / 4).ceil())
          .clamp(4, 24)
          .toInt();
      Future<void> copyMetricText(String text) async {
        await Clipboard.setData(ClipboardData(text: text));
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('تم نسخ النص'),
              duration: Duration(seconds: 1),
            ),
          );
        }
      }

      return Flexible(
        flex: contentFlex,
        fit: FlexFit.tight,
        child: Card(
          margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
          elevation: 1,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
            child: Column(
              children: [
                CircleAvatar(
                  radius: 19,
                  backgroundColor: color.withValues(alpha: .12),
                  child: Icon(icon, color: color, size: 20),
                ),
                const SizedBox(height: 7),
                GestureDetector(
                  onLongPress: () => copyMetricText(value),
                  child: Text(
                    value,
                    textAlign: TextAlign.center,
                    softWrap: true,
                    style: TextStyle(
                      color: color,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                GestureDetector(
                  onLongPress: () => copyMetricText(title),
                  child: Text(
                    title,
                    textAlign: TextAlign.center,
                    softWrap: true,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final filterOptions = ['الكل', ...types];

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
                    padding: const EdgeInsets.symmetric(
                      vertical: 13,
                      horizontal: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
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
                    padding: const EdgeInsets.symmetric(
                      vertical: 13,
                      horizontal: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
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
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              labelText: 'بحث عن مادة في المخزون',
              hintText: 'اكتب اسم المادة...',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (value) => setState(() => inventorySearchQuery = value),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          child: Align(
            alignment: Alignment.centerRight,
            child: Text(
              'تصفية حسب نوع المادة',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontWeight: FontWeight.bold,
              ),
            ),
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
                  onSelected: (_) =>
                      setState(() => inventoryTypeFilter = option),
                  selectedColor: const Color(0xFF947333).withValues(alpha: .20),
                  labelStyle: TextStyle(
                    color: selected ? const Color(0xFF947333) : null,
                    fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                  ),
                  side: BorderSide(
                    color: selected
                        ? const Color(0xFF947333)
                        : Theme.of(context).dividerColor,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Card(
            elevation: 1,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  const Icon(
                    Icons.filter_alt_outlined,
                    color: Color(0xFF287A55),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      inventoryTypeFilter == 'الكل'
                          ? 'إجمالي قيمة المخزون'
                          : 'إجمالي قيمة المواد بعد التصفية ($inventoryTypeFilter)',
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
                  child: Text(
                    allRows.isEmpty
                        ? 'لا توجد مواد مسجلة في المخزن'
                        : inventorySearchQuery.trim().isNotEmpty
                        ? 'لا توجد مادة بهذا الاسم'
                        : 'لا توجد مواد ضمن هذا التصنيف',
                  ),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(10, 4, 10, 16),
                  child: Card(
                    clipBehavior: Clip.antiAlias,
                    elevation: 1,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: ResponsiveDataTable(
                        headingRowColor: WidgetStateProperty.all(
                          Theme.of(context).colorScheme.surfaceContainerHighest,
                        ),
                        columnSpacing: 22,
                        columns: const [
                          DataColumn(label: Text('تسلسل')),
                          DataColumn(label: Text('اسم الصنف')),
                          DataColumn(label: Text('النوع')),
                          DataColumn(label: Text('الكمية المتوفرة')),
                          DataColumn(label: Text('آخر سعر شراء')),
                          DataColumn(label: Text('قيمتها')),
                          DataColumn(label: Text('الحالة')),
                        ],
                        rows: filteredRows.asMap().entries.map((entry) {
                          final row = entry.value;
                          final sequence = entry.key + 1;
                          final name = row['name'].toString();
                          final type = normalizeType(row['type']);
                          final quantity = stock(name, type);
                          final unit = row['unit']?.toString() ?? 'وحدة';
                          final lastPrice = latestPurchasePrice(name, type);
                          final available = quantity > 0.000001;
                          return DataRow(
                            cells: [
                              DataCell(Text(sequence.toString())),
                              DataCell(
                                Text(
                                  name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              DataCell(Text(type)),
                              DataCell(
                                Text('${quantity.toStringAsFixed(2)} $unit'),
                              ),
                              DataCell(Text(money(lastPrice))),
                              DataCell(Text(money(quantity * lastPrice))),
                              DataCell(
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color:
                                        (available ? Colors.green : Colors.red)
                                            .withValues(alpha: .10),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    available ? 'متوفر' : 'نافد',
                                    style: TextStyle(
                                      color: available
                                          ? Colors.green.shade700
                                          : Colors.red.shade700,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          );
                        }).toList(),
                      ),
                    ),
                  ),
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
                            Text(
                              money(balance),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            PopupMenuButton<String>(
                              onSelected: (action) {
                                if (action == 'edit') editParty(key, row);
                                if (action == 'delete') removeParty(key, row);
                              },
                              itemBuilder: (context) => const [
                                PopupMenuItem(
                                  value: 'edit',
                                  child: Text('تعديل'),
                                ),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Text('حذف'),
                                ),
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
    if (!hasPagePermission(8)) {
      msg('ليس لديك صلاحية لتنفيذ هذه العملية');
      return;
    }
    final invoiceId = debt['invoiceId']?.toString();
    final expenseId = debt['expenseId']?.toString();
    final linked =
        (invoiceId != null && invoiceId.isNotEmpty) ||
        (expenseId != null && expenseId.isNotEmpty);

    if (linked) {
      // السجلات المرتبطة بفاتورة أو مصروف لها أثر محاسبي؛ نسمح بتعديل
      // البيان والتاريخ فقط حتى لا ينفصل الدين عن الحركة الأصلية أو التسديدات.
      final v = await form(
        title: 'تعديل بيانات الدين',
        fields: [
          FormInput(
            'note',
            'البيان',
            initial: debt['note']?.toString() ?? '',
            required: false,
          ),
          FormInput(
            'date',
            'التاريخ',
            initial: debt['date']?.toString() ?? today(),
            isDate: true,
          ),
        ],
      );
      if (v == null) return;
      final debtBefore = Map<String, dynamic>.from(debt);
      final changedInvoiceRows = <Map<String, dynamic>>[];
      final changedExpenses = <Map<String, dynamic>>[];
      setState(() {
        debt['note'] = v['note'] ?? '';
        debt['date'] = v['date'];
        if (invoiceId != null && invoiceId.isNotEmpty) {
          final key = debt['direction'] == 'in' ? 'sales' : 'purchases';
          for (final row in data[key]!) {
            if (row['invoiceId']?.toString() == invoiceId) {
              row['date'] = v['date'];
              changedInvoiceRows.add(Map<String, dynamic>.from(row));
            }
          }
        }
        if (expenseId != null && expenseId.isNotEmpty) {
          for (final expense in data['expenses']!) {
            if (expense['expenseId']?.toString() == expenseId) {
              expense['date'] = v['date'];
              changedExpenses.add(Map<String, dynamic>.from(expense));
            }
          }
        }
        _appendAudit(
          'تعديل',
          'debts',
          recordId: debt['id']?.toString() ?? invoiceId ?? expenseId,
          details: {
            'before': debtBefore,
            'after': Map<String, dynamic>.from(debt),
            'note': v['note'],
            'date': v['date'],
            'changedInvoiceRows': changedInvoiceRows.length,
            'changedExpenses': changedExpenses.length,
          },
        );
      });
      await _queueSyncOperation(
        action: 'upsert',
        section: 'debts',
        recordId:
            debt['id']?.toString() ?? invoiceId ?? expenseId ?? 'linked-debt',
        payload: Map<String, dynamic>.from(debt),
      );
      if (invoiceId != null &&
          invoiceId.isNotEmpty &&
          changedInvoiceRows.isNotEmpty) {
        final key = debt['direction'] == 'in' ? 'sales' : 'purchases';
        final groups = invoiceGroups(key)
            .where((group) => group['invoiceId']?.toString() == invoiceId)
            .toList();
        final group = groups.isEmpty ? null : groups.first;
        await _queueSyncOperation(
          action: 'upsert',
          section: key,
          recordId: invoiceId,
          payload: {
            'invoiceId': invoiceId,
            'invoiceNumber': group?['invoiceNumber'],
            'rows': group?['rows'] ?? changedInvoiceRows,
            'date': v['date'],
            'party': group?['party'],
          },
        );
      }
      for (final expense in changedExpenses) {
        await _queueSyncOperation(
          action: 'upsert',
          section: 'expenses',
          recordId: expense['expenseId']?.toString() ?? expenseId!,
          payload: expense,
        );
      }
      await saveData();
      msg('تم تعديل بيانات الدين المرتبط');
      return;
    }

    final isIn = debt['direction'] == 'in';
    final v = await form(
      title: 'تعديل الدين',
      fields: [
        FormInput(
          'direction',
          'نوع الدين',
          options: const ['لنا', 'علينا'],
          initial: isIn ? 'لنا' : 'علينا',
        ),
        FormInput(
          'party',
          'اسم الطرف',
          initial: debt['party']?.toString() ?? '',
        ),
        FormInput(
          'amount',
          'قيمة الدين',
          initial: n(debt['amount']).toString(),
          numeric: true,
        ),
        FormInput(
          'remaining',
          'المبلغ المتبقي',
          initial: n(debt['remaining']).toString(),
          numeric: true,
        ),
        FormInput(
          'note',
          'البيان',
          initial: debt['note']?.toString() ?? '',
          required: false,
        ),
        FormInput(
          'date',
          'التاريخ',
          initial: debt['date']?.toString() ?? today(),
          isDate: true,
        ),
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
    if (party.isEmpty) {
      msg('أدخل اسم الطرف');
      return;
    }
    final newDirection = v['direction'] == 'لنا' ? 'in' : 'out';
    final oldParty = debt['party']?.toString() ?? '';
    final oldDirection = debt['direction']?.toString() ?? '';
    if ((oldParty != party || oldDirection != newDirection) &&
        data['debtPayments']!.any(
          (p) => p['party'] == oldParty && p['direction'] == oldDirection,
        )) {
      msg('لا يمكن تغيير الطرف أو نوع الدين لوجود تسديدات سابقة مرتبطة به');
      return;
    }
    final debtBefore = Map<String, dynamic>.from(debt);
    setState(() {
      debt['party'] = party;
      debt['direction'] = newDirection;
      debt['amount'] = amount;
      debt['remaining'] = remaining;
      debt['note'] = v['note'] ?? '';
      debt['date'] = v['date'];
      _appendAudit(
        'تعديل',
        'debts',
        recordId: debt['id']?.toString() ?? 'debt:$oldDirection:$oldParty',
        details: {
          'before': debtBefore,
          'after': Map<String, dynamic>.from(debt),
          'partyBefore': oldParty,
          'partyAfter': party,
          'amountAfter': amount,
          'remainingAfter': remaining,
        },
      );
    });
    await _queueSyncOperation(
      action: 'upsert',
      section: 'debts',
      recordId: debt['id']?.toString() ?? 'debt:$oldDirection:$oldParty',
      payload: Map<String, dynamic>.from(debt),
    );
    await saveData();
    msg('تم تعديل الدين');
  }

  Future<void> deleteDebt(Map<String, dynamic> debt) async {
    if (!hasPagePermission(8)) {
      msg('ليس لديك صلاحية لتنفيذ هذه العملية');
      return;
    }
    final invoiceId = debt['invoiceId']?.toString();
    final expenseId = debt['expenseId']?.toString();
    final party = debt['party']?.toString() ?? '';
    final direction = debt['direction']?.toString() ?? '';
    final linkedInvoice = invoiceId != null && invoiceId.isNotEmpty;
    final linkedExpense = expenseId != null && expenseId.isNotEmpty;

    if (linkedInvoice) {
      final key = direction == 'in' ? 'sales' : 'purchases';
      final group = invoiceGroups(
        key,
      ).where((g) => g['invoiceId']?.toString() == invoiceId).toList();
      if (group.isEmpty) {
        msg('تعذر العثور على الفاتورة المرتبطة بهذا الدين');
        return;
      }
      final rows = (group.first['rows'] as List).cast<Map<String, dynamic>>();
      final initialPaid = rows.isEmpty
          ? 0.0
          : (rows.first.containsKey('paidAmount')
                ? n(rows.first['paidAmount'])
                : (rows.first['payment'] == 'آجل'
                      ? 0.0
                      : n(rows.first['total'])));
      final paidAfterInvoice =
          (n(debt['amount']) - n(debt['remaining']) - initialPaid).clamp(
            0.0,
            double.infinity,
          );
      if (paidAfterInvoice > 0.000001) {
        msg(
          'لا يمكن حذف هذا الدين لأن جزءاً منه سُدد لاحقاً. احذف أو عالج التسديدات المرتبطة أولاً.',
        );
        return;
      }
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('حذف الدين والفاتورة المرتبطة'),
          content: const Text(
            'هذا الدين ناتج عن فاتورة. حذف الدين سيحذف الفاتورة المرتبطة أيضاً حتى لا تبقى الفاتورة دون دينها. هل تريد المتابعة؟',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حذف الفاتورة والدين'),
            ),
          ],
        ),
      );
      if (ok == true) await deleteInvoiceGroup(key, group.first);
      return;
    }

    if (linkedExpense) {
      final paidAfterInvoice = n(debt['amount']) - n(debt['remaining']);
      if (paidAfterInvoice > 0.000001) {
        msg('لا يمكن حذف هذا الدين لأن جزءاً منه سُدد لاحقاً.');
        return;
      }
    } else if (data['debtPayments']!.any(
      (p) => p['party'] == party && p['direction'] == direction,
    )) {
      msg(
        'لا يمكن حذف الدين لوجود تسديدات لهذا الطرف لا يمكن ربطها بدين محدد بأمان.',
      );
      return;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد حذف الدين'),
        content: Text(
          linkedExpense
              ? 'سيتم حذف المصروف الآجل والدين المرتبط به. هل تريد المتابعة؟'
              : 'هل تريد حذف هذا الدين؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final deletedDebt = Map<String, dynamic>.from(debt);
    final deletedExpense = linkedExpense
        ? data['expenses']!
              .where((e) => e['expenseId']?.toString() == expenseId)
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
        : <Map<String, dynamic>>[];
    setState(() {
      data['debts']!.remove(debt);
      if (linkedExpense)
        data['expenses']!.removeWhere(
          (e) => e['expenseId']?.toString() == expenseId,
        );
      _appendAudit(
        'حذف',
        'debts',
        recordId: debt['id']?.toString() ?? expenseId,
        details: {
          'deletedDebt': deletedDebt,
          'deletedExpenses': deletedExpense,
        },
      );
    });
    await _queueSyncOperation(
      action: 'delete',
      section: 'debts',
      recordId: debt['id']?.toString() ?? expenseId ?? 'debt:$direction:$party',
      payload: {
        'deletedRecord': deletedDebt,
        'deletedExpenses': deletedExpense,
      },
    );
    if (linkedExpense) {
      for (final row in deletedExpense) {
        await _queueSyncOperation(
          action: 'delete',
          section: 'expenses',
          recordId: row['expenseId']?.toString() ?? 'expense:$expenseId',
          payload: {'deletedRecord': row},
        );
      }
    }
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
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                        title: const Text(
                          'إجمالي الديون لنا',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: const Text('المبالغ المستحقة عند الزبائن'),
                        trailing: Text(
                          money(receivables),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Colors.green,
                            fontSize: 18,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Card(
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                        title: const Text(
                          'إجمالي الديون علينا',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: const Text('المبالغ المستحقة للموردين'),
                        trailing: Text(
                          money(payables),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Colors.redAccent,
                            fontSize: 18,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    FilledButton.icon(
                      onPressed: addDebtPayment,
                      icon: const Icon(Icons.payments_outlined),
                      label: const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text('تسديد دفعة'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () => showDebtsSummaryReport('تقارير الديون'),
                      icon: const Icon(Icons.assessment_outlined),
                      label: const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text('تقارير الديون'),
                      ),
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
    final movements = data['cashMovements']!
        .where((row) => _isWithinListRange('cashMovements', row))
        .toList();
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
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(money(n(row['amount']))),
                    IconButton(
                      tooltip: 'تعديل الحركة',
                      icon: const Icon(
                        Icons.edit_outlined,
                        color: Color(0xFFB89550),
                      ),
                      onPressed: () => editCashMovement(row),
                    ),
                    IconButton(
                      tooltip: 'حذف الحركة',
                      icon: const Icon(
                        Icons.delete_outline,
                        color: Colors.redAccent,
                      ),
                      onPressed: () => deleteCashMovement(row),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  // ---------------- الجرد والتقارير ----------------

  double periodSum(String key, String field, DateTime start, DateTime end) {
    if (key == 'sales' && field == 'total') {
      return data[key]!
          .where((row) {
            final date = rowDate(row);
            if (date == null) return false;
            final day = dateOnly(date);
            return !day.isBefore(dateOnly(start)) && !day.isAfter(dateOnly(end));
          })
          .fold<double>(0, (sum, row) => sum + salesNetRowTotal(row));
    }
    return data[key]!
        .where((row) {
          final date = rowDate(row);
          if (date == null) return false;

          final day = dateOnly(date);
          return !day.isBefore(dateOnly(start)) && !day.isAfter(dateOnly(end));
        })
        .fold<double>(0, (a, b) => a + n(b[field]));
  }

  double salesNetRowTotal(Map<String, dynamic> row) {
    final gross = n(row['total']);
    final discount = n(row['discountAmount']);
    final invoiceGross = n(row['invoiceTotal']);
    if (discount <= 0 || invoiceGross <= 0) return gross;
    return (gross - discount * gross / invoiceGross).clamp(0.0, gross).toDouble();
  }

  double salesType(String type, DateTime start, DateTime end) {
    return data['sales']!
        .where((row) {
          final date = rowDate(row);
          if (date == null) return false;
          final day = dateOnly(date);
          return normalizeType(row['type']) == type &&
              !day.isBefore(dateOnly(start)) &&
              !day.isAfter(dateOnly(end));
        })
        .fold<double>(0, (a, b) => a + salesNetRowTotal(b));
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

  Widget salesBreakdown(String title, DateTime start, DateTime end) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading(title, 'حسب التصنيفات التي يحددها المستخدم'),
        ...types.map(
          (type) => reportCategory('مبيعات $type', salesType(type, start, end)),
        ),
        reportCategory(
          'إجمالي المبيعات',
          periodSum('sales', 'total', start, end),
        ),
      ],
    );
  }

  double purchaseTypeSum(String type, DateTime start, DateTime end) {
    return data['purchases']!
        .where((row) {
          final date = rowDate(row);
          if (date == null) return false;
          final day = dateOnly(date);
          return normalizeType(row['type']) == type &&
              !day.isBefore(dateOnly(start)) &&
              !day.isAfter(dateOnly(end));
        })
        .fold<double>(0, (sum, row) => sum + salesNetRowTotal(row));
  }

  List<MapEntry<String, List<Map<String, dynamic>>>> _groupedExpenses(
    DateTime start,
    DateTime end,
  ) {
    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final expense in data['expenses']!) {
      final date = rowDate(expense);
      if (date == null) continue;
      final day = dateOnly(date);
      if (day.isBefore(dateOnly(start)) || day.isAfter(dateOnly(end))) continue;
      final name = (expense['name'] ?? '').toString().trim();
      final category = name.isEmpty ? 'مصروف غير مصنف' : name;
      grouped
          .putIfAbsent(category, () => <Map<String, dynamic>>[])
          .add(expense);
    }
    final entries = grouped.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    return entries;
  }

  Future<void> _showExpenseCategoryDetails(
    String category,
    List<Map<String, dynamic>> rows,
  ) async {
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
                    final dateLabel = date == null
                        ? 'تاريخ غير محدد'
                        : dateOnly(date).toIso8601String().substring(0, 10);
                    final note = (row['note'] ?? '').toString().trim();
                    return ListTile(
                      title: Text(money(n(row['amount']))),
                      subtitle: Text(
                        '$dateLabel • ${row['payment'] ?? 'غير محدد'}${note.isEmpty ? '' : '\n$note'}',
                      ),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('إغلاق'),
          ),
        ],
      ),
    );
  }

  List<Widget> _expenseBreakdown(DateTime start, DateTime end) {
    final groups = _groupedExpenses(start, end);
    return groups.map((entry) {
      final total = entry.value.fold<double>(
        0,
        (sum, row) => sum + n(row['amount']),
      );
      return Card(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
        child: ListTile(
          title: Text(entry.key),
          subtitle: Text('${entry.value.length} عملية • اضغط لعرض التفاصيل'),
          trailing: Text(
            money(total),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          onTap: () => _showExpenseCategoryDetails(entry.key, entry.value),
        ),
      );
    }).toList();
  }

  Widget purchasesExpensesBreakdown(
    String title,
    DateTime start,
    DateTime end,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading(title, 'تفصيل المشتريات والمصاريف حسب الفترة'),
        ...types.map(
          (type) => reportCategory(
            'مشتريات $type',
            purchaseTypeSum(type, start, end),
          ),
        ),
        heading('تفصيل المصاريف', 'اضغط على أي نوع مصروف لعرض عملياته'),
        ..._expenseBreakdown(start, end),
        reportCategory(
          'إجمالي المصاريف',
          periodSum('expenses', 'amount', start, end),
        ),
        reportCategory(
          'إجمالي المشتريات والمصاريف',
          periodSum('purchases', 'total', start, end) +
              periodSum('expenses', 'amount', start, end),
        ),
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
      revenue += salesNetRowTotal(row);
      estimatedCost +=
          n(row['quantity']) *
          unitCost(row['name'].toString(), normalizeType(row['type']));
    }
    return revenue -
        estimatedCost -
        periodSum('expenses', 'amount', start, end);
  }

  Widget profitLossBreakdown(DateTime start, DateTime end, String label) {
    final revenue = periodSum('sales', 'total', start, end);
    final expenses = periodSum('expenses', 'amount', start, end);
    final estimated = estimatedProfit(start, end);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading(
          'الأرباح والخسائر – $label',
          'تقدير مبني على المبيعات والتكلفة الحالية',
        ),
        reportCategory('إجمالي المبيعات', revenue),
        heading('تفصيل المصاريف', 'اضغط على أي نوع مصروف لعرض عملياته'),
        ..._expenseBreakdown(start, end),
        reportCategory('إجمالي المصاريف', expenses),
        reportCategory('الربح التقديري بعد التكلفة والمصاريف', estimated),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Text(
            'تنبيه: تكلفة الصنف هنا تعتمد على آخر تكلفة شراء مسجلة حالياً، وليست التكلفة التاريخية وقت البيع؛ لذلك الرقم تقديري وليس صافي ربح محاسبياً مؤكداً.',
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
      value +=
          stock(item['name'].toString(), type) *
          unitCost(item['name'].toString(), type);
    }
    return value;
  }

  double get receivables => data['debts']!
      .where((d) => d['direction'] == 'in')
      .fold<double>(0, (a, d) => a + n(d['remaining']));
  double get payables => data['debts']!
      .where((d) => d['direction'] == 'out')
      .fold<double>(0, (a, d) => a + n(d['remaining']));
  double get operatingCapital =>
      cashBalance + currentStockValue + receivables - payables;

  double invoicePaidSum(String key, DateTime start, DateTime end) {
    double result = 0;
    for (final invoice in invoiceGroups(key)) {
      final rows = (invoice['rows'] as List).cast<Map<String, dynamic>>();
      if (rows.isEmpty ||
          !rows.any((r) {
            final d = rowDate(r);
            if (d == null) return false;
            final day = dateOnly(d);
            return !day.isBefore(dateOnly(start)) &&
                !day.isAfter(dateOnly(end));
          }))
        continue;
      final first = rows.first;
      result += first.containsKey('paidAmount')
          ? n(first['paidAmount'])
          : (first['payment'] == 'آجل'
                ? 0
                : rows.fold<double>(0, (a, r) => a + n(r['total'])));
    }
    return result;
  }

  double invoiceBalanceSum(String key, DateTime start, DateTime end) {
    double result = 0;
    for (final invoice in invoiceGroups(key)) {
      final rows = (invoice['rows'] as List).cast<Map<String, dynamic>>();
      if (rows.isEmpty ||
          !rows.any((r) {
            final d = rowDate(r);
            if (d == null) return false;
            final day = dateOnly(d);
            return !day.isBefore(dateOnly(start)) &&
                !day.isAfter(dateOnly(end));
          }))
        continue;
      final first = rows.first;
      result += first.containsKey('balance')
          ? n(first['balance'])
          : (first['payment'] == 'آجل'
                ? rows.fold<double>(0, (a, r) => a + n(r['total']))
                : 0);
    }
    return result;
  }

  List<Map<String, dynamic>> _cashLedgerEvents() {
    final events = <Map<String, dynamic>>[];
    void add(
      Map<String, dynamic> row,
      String type,
      String note,
      String party,
      double incoming,
      double outgoing, {
      String? invoiceKey,
      Map<String, dynamic>? invoice,
    }) {
      final date = parseDate(
        row['createdAt'] ??
            row['created_at'] ??
            row['timestamp'] ??
            row['date'],
      );
      if (date == null || (incoming <= 0 && outgoing <= 0)) return;
      events.add({
        'date': date,
        'type': type,
        'note': note,
        'party': party,
        'incoming': incoming,
        'outgoing': outgoing,
        'invoiceKey': invoiceKey,
        'invoice': invoice,
      });
    }

    for (final key in ['sales', 'purchases']) {
      for (final invoice in invoiceGroups(key)) {
        final rows = (invoice['rows'] as List).cast<Map<String, dynamic>>();
        if (rows.isEmpty) continue;
        final first = rows.first;
        final paid = first.containsKey('paidAmount')
            ? n(first['paidAmount'])
            : (first['payment'] == 'آجل'
                  ? 0.0
                  : rows.fold<double>(0, (a, r) => a + n(r['total'])));
        final number = invoice['invoiceNumber']?.toString();
        final label =
            '${key == 'sales' ? 'فاتورة بيع' : 'فاتورة شراء'}${number == null || number.isEmpty ? '' : ' رقم $number'}';
        add(
          first,
          key == 'sales' ? 'قبض مبيعات' : 'دفع مشتريات',
          label,
          (invoice['party'] ?? first['customer'] ?? first['supplier'] ?? '—')
              .toString(),
          key == 'sales' ? paid : 0,
          key == 'purchases' ? paid : 0,
          invoiceKey: key,
          invoice: invoice,
        );
      }
    }
    for (final row in data['expenses']!) {
      if (row['payment'] == 'آجل' || row['payment'] == 'داخلي') continue;
      add(
        row,
        'مصروف',
        (row['name'] ?? row['note'] ?? 'مصروف').toString(),
        (row['supplier'] ?? row['party'] ?? '—').toString(),
        0,
        n(row['amount']),
      );
    }
    for (final row in data['debtPayments']!) {
      if (row['direction'] == 'in') {
        add(
          row,
          'قبض دين',
          'تسديد دين',
          (row['party'] ?? '').toString(),
          n(row['amount']),
          0,
        );
      } else {
        add(
          row,
          'تسديد دين',
          'دفعة لمورد',
          (row['party'] ?? '').toString(),
          0,
          n(row['amount']),
        );
      }
    }
    for (final row in data['cashMovements']!) {
      if (row['type'] == 'إيداع') {
        add(
          row,
          'إيداع',
          (row['note'] ?? 'إيداع').toString(),
          '—',
          n(row['amount']),
          0,
        );
      } else {
        add(
          row,
          'سحب شخصي',
          (row['note'] ?? 'سحب شخصي').toString(),
          'صاحب النشاط التجاري',
          0,
          n(row['amount']),
        );
      }
    }
    // Display the cash ledger in chronological order: oldest first.
    events.sort(
      (a, b) => (a['date'] as DateTime).compareTo(b['date'] as DateTime),
    );
    return events;
  }

  List<Map<String, dynamic>> _cashLedgerRows(DateTime start, DateTime end) {
    final events = _cashLedgerEvents();
    final netAfterStart = events
        .where(
          (e) => !dateOnly(e['date'] as DateTime).isBefore(dateOnly(start)),
        )
        .fold<double>(0, (sum, e) => sum + n(e['incoming']) - n(e['outgoing']));
    final opening = cashBalance - netAfterStart;
    var running = opening;
    final result = <Map<String, dynamic>>[];
    for (final event in events) {
      final day = dateOnly(event['date'] as DateTime);
      if (day.isBefore(dateOnly(start)) || day.isAfter(dateOnly(end))) continue;
      running += n(event['incoming']) - n(event['outgoing']);
      result.add({
        ...event,
        'balance': running,
        'dateText': (event['date'] as DateTime).toIso8601String().substring(
          0,
          10,
        ),
      });
    }
    return result;
  }

  List<String> reportLines(String id, DateTime start, DateTime end) {
    final lines = <String>[];
    bool inRange(Map<String, dynamic> row) {
      final d = rowDate(row);
      if (d == null) return false;
      final day = dateOnly(d);
      return !day.isBefore(dateOnly(start)) && !day.isAfter(dateOnly(end));
    }

    if (id == 'sales') {
      final rows = data['sales']!.where(inRange).toList();
      lines.add(
        'عدد فواتير البيع: ${invoiceGroups('sales').where((g) => (g['rows'] as List).any((r) => inRange(r))).length}',
      );
      lines.add(
        'إجمالي المبيعات: ${money(rows.fold<double>(0, (a, r) => a + n(r['total'])))}',
      );
      lines.add(
        'المقبوض فعلياً: ${money(invoicePaidSum('sales', start, end))}',
      );
      lines.add(
        'المتبقي من فواتير الفترة: ${money(invoiceBalanceSum('sales', start, end))}',
      );
    } else if (id == 'purchases' || id == 'purchaseItems') {
      final rows = data['purchases']!.where(inRange).toList();
      lines.add('عدد بنود المشتريات: ${rows.length}');
      lines.add(
        'إجمالي المشتريات: ${money(rows.fold<double>(0, (a, r) => a + n(r['total'])))}',
      );
      lines.add(
        'المدفوع للموردين: ${money(invoicePaidSum('purchases', start, end))}',
      );
      lines.add(
        'المتبقي للموردين من فواتير الفترة: ${money(invoiceBalanceSum('purchases', start, end))}',
      );
      for (final row in rows) {
        lines.add(
          '${rowDate(row)?.toIso8601String().substring(0, 10) ?? 'غير محدد'} — ${row['name'] ?? 'صنف'} — ${row['type'] ?? ''} — ${n(row['quantity']).toStringAsFixed(2)} ${row['unit'] ?? ''} — ${money(n(row['total']))} — ${row['payment'] ?? ''}',
        );
      }
    } else if (id == 'expensesOnly') {
      final expenses = data['expenses']!.where(inRange).toList();
      lines.add('عدد عمليات المصاريف: ${expenses.length}');
      lines.add(
        'إجمالي المصاريف: ${money(expenses.fold<double>(0, (sum, row) => sum + n(row['amount'])))}',
      );
      for (final row in expenses) {
        lines.add(
          '${rowDate(row)?.toIso8601String().substring(0, 10) ?? 'غير محدد'} — ${row['name'] ?? 'مصروف'} — ${money(n(row['amount']))} — ${row['note'] ?? ''}',
        );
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
      final netAfterStart = events
          .where(
            (event) =>
                !dateOnly(event['date'] as DateTime).isBefore(dateOnly(start)),
          )
          .fold<double>(
            0,
            (sum, event) => sum + n(event['incoming']) - n(event['outgoing']),
          );
      final opening = cashBalance - netAfterStart;
      final periodEvents = events.where((event) {
        final day = dateOnly(event['date'] as DateTime);
        return !day.isBefore(dateOnly(start)) && !day.isAfter(dateOnly(end));
      }).toList();
      final incoming = periodEvents.fold<double>(
        0,
        (sum, event) => sum + n(event['incoming']),
      );
      final outgoing = periodEvents.fold<double>(
        0,
        (sum, event) => sum + n(event['outgoing']),
      );
      lines.add('رصيد بداية الفترة: ${money(opening)}');
      lines.add('إجمالي المقبوضات النقدية الفعلية: ${money(incoming)}');
      lines.add('إجمالي المدفوعات النقدية الفعلية: ${money(outgoing)}');
      lines.add('رصيد نهاية الفترة: ${money(opening + incoming - outgoing)}');
      lines.add('تفاصيل حركة الصندوق حسب الفواتير والعمليات:');
      var running = opening;
      if (periodEvents.isEmpty) lines.add('لا توجد حركات نقدية خلال الفترة.');
      for (final event in periodEvents) {
        running += n(event['incoming']) - n(event['outgoing']);
        final date = (event['date'] as DateTime).toIso8601String().substring(
          0,
          10,
        );
        lines.add(
          '$date — ${event['type']} — ${event['note']} — ${event['party']} — مقبوض: ${money(n(event['incoming']))} — مدفوع: ${money(n(event['outgoing']))} — الرصيد: ${money(running)}',
        );
      }
      lines.add(
        'تنبيه: لا تُحتسب قيمة الفواتير الآجلة أو الجزء غير المقبوض/المدفوع ضمن حركة النقدية الفعلية.',
      );
    } else if (id == 'withdrawals') {
      final rows =
          data['cashMovements']!
              .where((r) => r['type'] == 'سحب شخصي' && inRange(r))
              .toList()
            ..sort(
              (a, b) => (rowDate(b) ?? DateTime(2000)).compareTo(
                rowDate(a) ?? DateTime(2000),
              ),
            );
      final total = rows.fold<double>(0, (sum, row) => sum + n(row['amount']));
      lines.add('عدد عمليات السحب الشخصي: ${rows.length}');
      lines.add('إجمالي السحب الشخصي خلال الفترة: ${money(total)}');
      lines.add('تفاصيل السحوبات:');
      if (rows.isEmpty) {
        lines.add('لا توجد سحوبات شخصية خلال الفترة المحددة.');
      } else {
        for (final row in rows) {
          final date = rowDate(row);
          final dateText = date == null
              ? 'تاريخ غير محدد'
              : date.toIso8601String().substring(0, 10);
          final note = (row['note'] ?? '').toString().trim();
          lines.add(
            '$dateText — ${money(n(row['amount']))}${note.isEmpty ? '' : ' — $note'}',
          );
        }
      }
    } else if (id == 'debts') {
      lines.add('إجمالي ديون الزبائن: ${money(receivables)}');
      lines.add('إجمالي ديون الموردين: ${money(payables)}');
      for (final d in data['debts']!.where((r) => n(r['remaining']) > 0)) {
        lines.add(
          '${d['party']} — ${d['direction'] == 'in' ? 'لنا' : 'علينا'}: ${money(n(d['remaining']))}',
        );
      }
    } else if (id == 'inventory') {
      var emptyCount = 0;
      for (final item in stockItems) {
        final name = item['name'].toString();
        final type = normalizeType(item['type']);
        final qty = stock(name, type);
        final status = qty <= 0.000001 ? 'نافد' : 'متوفر';
        if (status == 'نافد') emptyCount++;
        lines.add(
          '$name ($type): ${qty.toStringAsFixed(2)} ${item['unit'] ?? ''} — القيمة: ${money(qty * unitCost(name, type))} — الحالة: $status',
        );
      }
      lines.add('عدد الأصناف والمواد: ${stockItems.length}');
      lines.add('الأصناف النافدة: $emptyCount');
      lines.add('إجمالي قيمة المخزون: ${money(currentStockValue)}');
    } else if (id == 'profit') {
      final salesRows = data['sales']!.where(inRange).toList();
      final revenue = salesRows.fold<double>(
        0,
        (sum, row) => sum + n(row['total']),
      );
      double goodsCost = 0;
      lines.add('إجمالي المبيعات: ${money(revenue)}');
      lines.add('تكلفة المواد المباعة وفق آخر تكلفة شراء مسجلة:');
      for (final row in salesRows) {
        final cost =
            n(row['quantity']) *
            unitCost(row['name'].toString(), normalizeType(row['type']));
        goodsCost += cost;
        lines.add(
          '${row['name'] ?? 'صنف'} — كمية ${n(row['quantity']).toStringAsFixed(2)} — تكلفة الوحدة الحالية ${money(unitCost(row['name'].toString(), normalizeType(row['type'])))} — تكلفة البضاعة ${money(cost)}',
        );
      }
      final expensesTotal = periodSum('expenses', 'amount', start, end);
      lines.add('إجمالي تكلفة المواد المباعة: ${money(goodsCost)}');
      lines.add('تفصيل المصاريف حسب النوع:');
      for (final entry in _groupedExpenses(start, end)) {
        lines.add(
          '${entry.key}: ${money(entry.value.fold<double>(0, (sum, row) => sum + n(row['amount'])))}',
        );
      }
      lines.add('إجمالي المصاريف: ${money(expensesTotal)}');
      lines.add(
        'الربح التقديري بعد خصم تكلفة المواد ومصاريف التشغيل: ${money(revenue - goodsCost - expensesTotal)}',
      );
      lines.add(
        'تنبيه: هذا تقدير يعتمد على آخر تكلفة شراء مسجلة حالياً، وليس ربحاً محاسبياً نهائياً أو تكلفة تاريخية وقت البيع.',
      );
    } else if (id == 'best') {
      final totals = <String, double>{};
      final revenues = <String, double>{};
      for (final r in data['sales']!.where(inRange)) {
        final name = r['name'].toString();
        totals[name] = (totals[name] ?? 0) + n(r['quantity']);
        revenues[name] = (revenues[name] ?? 0) + n(r['total']);
      }
      final names = totals.keys.toList()
        ..sort((a, b) => (totals[b] ?? 0).compareTo(totals[a] ?? 0));
      for (final name in names)
        lines.add(
          '$name: ${(totals[name] ?? 0).toStringAsFixed(2)} — ${money(revenues[name] ?? 0)}',
        );
      if (names.isEmpty) lines.add('لا توجد مبيعات خلال الفترة.');
    }
    return lines;
  }

  Future<void> exportReportExcel(String title, List<String> lines) async {
    try {
      String cell(String value) =>
          '<Cell><Data ss:Type="String">${const HtmlEscape().convert(value)}</Data></Cell>';
      // Preserve report detail while distributing compound movement rows into
      // separate spreadsheet columns instead of placing every line in column A.
      final parsedRows = <List<String>>[];
      for (final line in lines) {
        final parts = line.contains(' — ')
            ? line.split(' — ')
            : (line.contains(':')
                  ? [
                      line.substring(0, line.indexOf(':')).trim(),
                      line.substring(line.indexOf(':') + 1).trim(),
                    ]
                  : [line]);
        parsedRows.add(parts);
      }
      final columnCount = parsedRows.fold<int>(
        1,
        (m, row) => row.length > m ? row.length : m,
      );
      final header = List<String>.generate(
        columnCount,
        (i) => i == 0 ? 'البيان' : 'التفصيل ${i + 1}',
      );
      final allRows = <List<String>>[
        [title],
        ['تاريخ التصدير', DateTime.now().toIso8601String()],
        header,
        ...parsedRows,
      ];
      final rows = allRows
          .map(
            (row) =>
                '<Row>${List<String>.generate(columnCount, (i) => cell(i < row.length ? row[i] : '')).join()}</Row>',
          )
          .join();
      final xml =
          '<?xml version="1.0" encoding="UTF-8"?><?mso-application progid="Excel.Sheet"?><Workbook xmlns="urn:schemas-microsoft-com:office:spreadsheet" xmlns:ss="urn:schemas-microsoft-com:office:spreadsheet"><Worksheet ss:Name="Report"><Table>$rows</Table></Worksheet></Workbook>';
      final directory = await FilePicker.platform.getDirectoryPath(
        dialogTitle: 'اختر مجلد حفظ تقرير Excel',
      );
      if (directory == null || directory.trim().isEmpty) return;
      final safeName = title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      var file = File('$directory/$safeName.xls');
      var suffix = 1;
      while (await file.exists()) {
        file = File('$directory/${safeName}_$suffix.xls');
        suffix++;
      }
      await file.writeAsString(xml, encoding: utf8, flush: true);
      msg('تم تصدير التقرير إلى ملف Excel: ${file.uri.pathSegments.last}');
    } catch (e) {
      msg('تعذر تصدير ملف Excel: $e');
    }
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
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(
            title: const Text('تفاصيل حركة الصندوق'),
            actions: [
              IconButton(
                tooltip: 'طباعة / PDF',
                icon: const Icon(Icons.picture_as_pdf_outlined),
                onPressed: () => printPdfReport(
                  'تفاصيل حركة الصندوق',
                  lines,
                  dateOnly(DateTime.tryParse(date) ?? DateTime.now()),
                  dateOnly(DateTime.tryParse(date) ?? DateTime.now()),
                ),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              Card(
                child: ListTile(
                  leading: const Icon(Icons.event),
                  title: const Text('التاريخ'),
                  subtitle: Text(date),
                ),
              ),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.swap_horiz),
                  title: const Text('نوع الحركة'),
                  subtitle: Text(type),
                ),
              ),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: const Text('الجهة'),
                  subtitle: Text(party),
                ),
              ),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.description_outlined),
                  title: const Text('البيان'),
                  subtitle: Text(note),
                ),
              ),
              Card(
                child: ListTile(
                  title: const Text('المقبوض'),
                  trailing: Text(
                    money(incoming),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.green,
                    ),
                  ),
                ),
              ),
              Card(
                child: ListTile(
                  title: const Text('المدفوع'),
                  trailing: Text(
                    money(outgoing),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.redAccent,
                    ),
                  ),
                ),
              ),
              Card(
                child: ListTile(
                  title: const Text('الرصيد بعد الحركة'),
                  trailing: Text(
                    money(balance),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  PdfPageFormat reportPageFormat(String paperSize) {
    switch (paperSize) {
      case 'a4':
        return PdfPageFormat.a4;
      case 'a5':
        return PdfPageFormat.a5;
      case '58':
        return PdfPageFormat(58 * PdfPageFormat.mm, 500 * PdfPageFormat.mm,
            marginAll: 4 * PdfPageFormat.mm);
      default:
        return PdfPageFormat(80 * PdfPageFormat.mm, 500 * PdfPageFormat.mm,
            marginAll: 5 * PdfPageFormat.mm);
    }
  }

  Future<Uint8List> buildReportPdf(
    String title,
    List<String> lines,
    DateTime start,
    DateTime end,
    String paperSize,
  ) async {
    final fontData = await rootBundle.load(
      'assets/fonts/NotoSansArabic-Regular.ttf',
    );
    final arabicFont = pw.Font.ttf(fontData);
    final doc = pw.Document();
    final rows = <List<String>>[];
    for (final line in lines) {
      final separator = line.indexOf(':');
      if (separator > 0 && separator < line.length - 1) {
        rows.add([line.substring(0, separator).trim(),
          line.substring(separator + 1).trim()]);
      } else {
        rows.add([line.trim(), '']);
      }
    }
    final thermal = paperSize == '58' || paperSize == '80';
    final fontScale = paperSize == '58' ? .78 : paperSize == '80' ? .9 : 1.0;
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
        '{اسم النشاط التجاري}\\nالعنوان: {العنوان}\\nالهاتف: {الهاتف}').toString();
    final footerTemplate = (footerConfig['content'] ??
        'صفحة {صفحة} من {عدد الصفحات}').toString();
    String replacePrintTokens(String template, {int? pageNumber, int? pagesCount}) {
      final printedAt = DateTime.now().toIso8601String()
          .substring(0, 16).replaceFirst('T', ' ');
      return template
          .replaceAll('{اسم النشاط التجاري}', (settings['storeName'] ?? 'اسم النشاط التجاري').toString())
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
        return PdfColor(((parsed >> 16) & 255) / 255,
            ((parsed >> 8) & 255) / 255, (parsed & 255) / 255);
      } catch (_) {
        return PdfColors.grey700;
      }
    }
    pw.Widget decoration(String template, Map<String, dynamic> config,
        {int? pageNumber, int? pagesCount}) {
      final size = ((config['fontSize'] as num?)?.toDouble() ?? 9.0) * fontScale;
      final spacing = (config['lineSpacing'] as num?)?.toDouble() ?? 2.0;
      final alignment = (config['alignment'] ?? 'وسط').toString();
      final align = alignment == 'يمين' ? pw.Alignment.centerRight
          : alignment == 'يسار' ? pw.Alignment.centerLeft : pw.Alignment.center;
      final textAlign = alignment == 'يمين' ? pw.TextAlign.right
          : alignment == 'يسار' ? pw.TextAlign.left : pw.TextAlign.center;
      final parts = replacePrintTokens(template, pageNumber: pageNumber,
          pagesCount: pagesCount).split('\\n');
      return pw.Directionality(
        textDirection: pw.TextDirection.rtl,
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          mainAxisSize: pw.MainAxisSize.min,
          children: [for (var i = 0; i < parts.length; i++) ...[
            if (i > 0) pw.SizedBox(height: spacing),
            pw.Align(alignment: align, child: pw.Text(parts[i],
              textDirection: pw.TextDirection.rtl,
              textAlign: textAlign,
              style: pw.TextStyle(font: arabicFont, fontSize: size,
                color: pdfColor((config['color'] ?? '#666666').toString())))),
          ]]),
      );
    }
    pw.Widget cell(String value, {bool header = false}) => pw.Container(
      alignment: pw.Alignment.centerRight,
      padding: pw.EdgeInsets.symmetric(horizontal: thermal ? 3 : 8,
          vertical: thermal ? 4 : 7),
      child: pw.Text(value, textDirection: pw.TextDirection.rtl,
        style: pw.TextStyle(font: arabicFont,
          fontSize: (header ? 10 : 9) * fontScale,
          fontWeight: header ? pw.FontWeight.bold : pw.FontWeight.normal)));
    doc.addPage(pw.MultiPage(
      pageFormat: reportPageFormat(paperSize),
      margin: pw.EdgeInsets.zero,
      theme: pw.ThemeData.withFont(base: arabicFont, bold: arabicFont),
      header: (_) => pw.Padding(
        padding: pw.EdgeInsets.fromLTRB(thermal ? 3 : 28, thermal ? 8 : 16,
            thermal ? 3 : 28, 8),
        child: decoration(headerTemplate, headerConfig)),
      footer: (ctx) => pw.Padding(
        padding: pw.EdgeInsets.fromLTRB(thermal ? 3 : 28, 4,
            thermal ? 3 : 28, thermal ? 8 : 16),
        child: decoration(footerTemplate, footerConfig,
            pageNumber: ctx.pageNumber, pagesCount: ctx.pagesCount)),
      build: (ctx) => [
        pw.Directionality(textDirection: pw.TextDirection.rtl,
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Center(child: pw.Text(title, textAlign: pw.TextAlign.center,
                style: pw.TextStyle(font: arabicFont,
                  fontSize: 15 * fontScale, fontWeight: pw.FontWeight.bold))),
              pw.SizedBox(height: 4),
              pw.Center(child: pw.Text(
                'الفترة: ${start.toIso8601String().substring(0, 10)} إلى ${end.toIso8601String().substring(0, 10)}',
                style: pw.TextStyle(font: arabicFont, fontSize: 9 * fontScale))),
              pw.SizedBox(height: thermal ? 6 : 14),
            ])),
        pw.Directionality(textDirection: pw.TextDirection.rtl,
          child: pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey400, width: .6),
            columnWidths: {0: const pw.FlexColumnWidth(2),
              1: const pw.FlexColumnWidth(1.25)},
            children: [
              pw.TableRow(decoration: const pw.BoxDecoration(
                color: PdfColor(.94, .92, .87)),
                children: [cell('القيمة / التفاصيل', header: true),
                  cell('البيان', header: true)]),
              ...rows.map((row) => pw.TableRow(
                children: [cell(row[1]), cell(row[0])])),
            ])),
      ],
    ));
    return doc.save();
  }

  Future<void> printPdfReport(
    String title, List<String> lines, DateTime start, DateTime end,
  ) async {
    var selectedPaper = (settings['invoicePaperSize'] ?? 'a4').toString();
    if (!const ['a4', 'a5', '58', '80'].contains(selectedPaper)) {
      selectedPaper = 'a4';
    }
    String paperFor(PdfPageFormat format) {
      if ((format.width - PdfPageFormat.a4.width).abs() < 2) return 'a4';
      if ((format.width - PdfPageFormat.a5.width).abs() < 2) return 'a5';
      return format.width < 65 * PdfPageFormat.mm ? '58' : '80';
    }
    final reportName = '${title.replaceAll(RegExp(r'[^\\w\\u0600-\\u06FF-]'), '_')}.pdf';
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => StatefulBuilder(builder: (previewContext, refresh) =>
        Scaffold(
          backgroundColor: const Color(0xFFE5E5E5),
          appBar: AppBar(
            backgroundColor: const Color(0xFF171717),
            foregroundColor: Colors.white,
            title: const Text('معاينة وتصدير التقرير'),
            centerTitle: true,
          ),
          body: SafeArea(child: PdfPreview(
            key: ValueKey(selectedPaper),
            initialPageFormat: reportPageFormat(selectedPaper),
            pageFormats: {'A4': PdfPageFormat.a4, 'A5': PdfPageFormat.a5,
              '58 mm': reportPageFormat('58'), '80 mm': reportPageFormat('80')},
            build: (_) => buildReportPdf(title, lines, start, end, selectedPaper),
            allowPrinting: false, allowSharing: true,
            canChangeOrientation: false, canChangePageFormat: true,
            canDebug: false,
            maxPageWidth: selectedPaper == '58' ? 180
                : selectedPaper == '80' ? 250 : 620,
            previewPageMargin: const EdgeInsets.all(14),
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 18),
            scrollViewDecoration: const BoxDecoration(color: Color(0xFFE5E5E5)),
            onPageFormatChanged: (format) {
              final next = paperFor(format);
              if (next != selectedPaper) refresh(() => selectedPaper = next);
            },
            pdfFileName: reportName,
            actionBarTheme: const PdfActionBarTheme(
              backgroundColor: Color(0xFF805B08), iconColor: Colors.white,
              height: 64, elevation: 0, alignment: WrapAlignment.spaceAround),
            actions: [
              IconButton(tooltip: 'حفظ PDF', icon: const Icon(Icons.save_alt),
                onPressed: () async {
                  try {
                    final bytes = await buildReportPdf(title, lines, start, end, selectedPaper);
                    await FilePicker.platform.saveFile(dialogTitle: 'حفظ التقرير PDF',
                      fileName: reportName, bytes: bytes, type: FileType.custom,
                      allowedExtensions: const ['pdf']);
                  } catch (error) {
                    if (previewContext.mounted) ScaffoldMessenger.of(previewContext)
                      .showSnackBar(SnackBar(content: Text('تعذر حفظ PDF: $error')));
                  }
                }),
              IconButton(tooltip: 'طباعة', icon: const Icon(Icons.print),
                onPressed: () async {
                  final bytes = await buildReportPdf(title, lines, start, end, selectedPaper);
                  if (settings['invoicePrintMethod'] == 'thermal' &&
                      (selectedPaper == '58' || selectedPaper == '80')) {
                    await printReportThermal(bytes, selectedPaper);
                  } else {
                    try {
                      await Printing.layoutPdf(name: reportName,
                        format: reportPageFormat(selectedPaper),
                        dynamicLayout: false, onLayout: (_) async => bytes);
                    } catch (error) { msg('تعذرت طباعة التقرير: $error'); }
                  }
                }),
            ],
          )),
        )),
    ));
  }

  Future<void> printReportThermal(Uint8List pdfBytes, String paperWidth) async {
    final connection = settings['invoicePrinterType']?.toString() ?? 'network';
    final address = settings['invoicePrinterAddress']?.toString().trim() ?? '';
    final manager = PrinterManager.instance;
    final printerType = switch (connection) {
      'bluetooth' => PrinterType.bluetooth,
      'usb' => PrinterType.usb,
      _ => PrinterType.network,
    };
    try {
      if (connection != 'usb' && address.isEmpty) {
        msg('الرجاء الاتصال بالطابعة الحرارية ثم المحاولة مرة أخرى.');
        return;
      }
      bool connected;
      switch (connection) {
        case 'bluetooth':
          connected = await manager.connect(type: printerType,
            model: BluetoothPrinterInput(
              name: settings['invoicePrinterName']?.toString(),
              address: address, isBle: false, autoConnect: true));
          break;
        case 'usb':
          connected = await manager.connect(type: printerType,
            model: UsbPrinterInput(
              name: settings['invoicePrinterName']?.toString(),
              vendorId: settings['invoicePrinterVendorId']?.toString(),
              productId: settings['invoicePrinterProductId']?.toString()));
          break;
        default:
          final port = int.tryParse(settings['invoicePrinterPort']?.toString() ?? '9100') ?? 9100;
          connected = await manager.connect(type: printerType,
            model: TcpPrinterInput(ipAddress: address, port: port));
      }
      if (!connected) { msg('تعذر الاتصال بالطابعة الحرارية.'); return; }
      final profile = await CapabilityProfile.load();
      final generator = Generator(paperWidth == '58' ? PaperSize.mm58 : PaperSize.mm80, profile);
      final output = <int>[];
      var count = 0;
      await for (final page in Printing.raster(pdfBytes,
          dpi: paperWidth == '58' ? 168 : 183)) {
        output.addAll(generator.imageRaster(page.asImage(), align: PosAlign.center));
        output.addAll(generator.feed(1));
        count++;
      }
      if (count == 0 || output.isEmpty) throw Exception('تعذر تجهيز التقرير للطباعة.');
      output.addAll(generator.feed(2));
      output.addAll(generator.cut());
      if (printerType == PrinterType.bluetooth) {
        await Future<void>.delayed(const Duration(milliseconds: 1000));
      }
      final sent = await manager.send(type: printerType, bytes: output);
      if (!sent) throw Exception('تعذر إرسال التقرير إلى الطابعة.');
      await manager.disconnect(type: printerType);
      msg('تم إرسال التقرير إلى الطابعة الحرارية');
    } catch (error) {
      try { await manager.disconnect(type: printerType); } catch (_) {}
      msg('تعذرت الطباعة الحرارية: $error');
    }
  }

  Future<void> showWithdrawalsReport(String title) async {
    final now = dateOnly(DateTime.now());
    final weekStart = weekStartFor(now);
    final monthStart = DateTime(now.year, now.month, 1);
    DateTime? customStart;
    DateTime? customEnd;
    String dateText(DateTime? date) =>
        date == null ? 'غير محدد' : date.toIso8601String().substring(0, 10);
    List<Map<String, dynamic>> rowsFor(DateTime? start, DateTime? end) =>
        data['cashMovements']!.where((row) {
          final d = rowDate(row);
          if (row['type'] != 'سحب شخصي' || d == null) return false;
          final day = dateOnly(d);
          if (start != null && day.isBefore(start)) return false;
          if (end != null && day.isAfter(end)) return false;
          return true;
        }).toList()..sort(
          (a, b) => (rowDate(b) ?? DateTime(2000)).compareTo(
            rowDate(a) ?? DateTime(2000),
          ),
        );
    double totalOf(List<Map<String, dynamic>> rows) =>
        rows.fold<double>(0, (sum, row) => sum + n(row['amount']));
    final todayRows = rowsFor(now, now);
    final weekRows = rowsFor(weekStart, now);
    final monthRows = rowsFor(monthStart, now);

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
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
              appBar: AppBar(
                title: Text(title),
                actions: [
                  IconButton(
                    tooltip: 'طباعة / PDF',
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    onPressed: () => printPdfReport(
                      title,
                      lines,
                      customStart ??
                          (rows.isEmpty
                              ? now
                              : dateOnly(rowDate(rows.last) ?? now)),
                      customEnd ?? now,
                    ),
                  ),
                ],
              ),
              body: ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  heading(
                    'ملخص السحوبات الشخصية',
                    'عرض كامل الشاشة مع تفاصيل العمليات',
                  ),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            'ملخص الفترات',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 8),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: ResponsiveDataTable(
                              columns: const [
                                DataColumn(label: Text('الفترة')),
                                DataColumn(label: Text('إجمالي السحب')),
                                DataColumn(label: Text('عدد العمليات')),
                              ],
                              rows: [
                                DataRow(
                                  cells: [
                                    const DataCell(Text('اليوم')),
                                    DataCell(Text(money(totalOf(todayRows)))),
                                    DataCell(Text('${todayRows.length}')),
                                  ],
                                ),
                                DataRow(
                                  cells: [
                                    const DataCell(Text('الأسبوع')),
                                    DataCell(Text(money(totalOf(weekRows)))),
                                    DataCell(Text('${weekRows.length}')),
                                  ],
                                ),
                                DataRow(
                                  cells: [
                                    const DataCell(Text('الشهر')),
                                    DataCell(Text(money(totalOf(monthRows)))),
                                    DataCell(Text('${monthRows.length}')),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  heading('تفاصيل السحوبات', 'حدد فترة زمنية لعرض العمليات'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () async {
                          final a = await showDatePicker(
                            context: pageContext,
                            initialDate: customStart ?? now,
                            firstDate: DateTime(2000),
                            lastDate: DateTime(2100),
                            helpText: 'تاريخ البداية',
                          );
                          if (a == null || !pageContext.mounted) return;
                          final b = await showDatePicker(
                            context: pageContext,
                            initialDate:
                                customEnd ?? (now.isBefore(a) ? a : now),
                            firstDate: a,
                            lastDate: DateTime(2100),
                            helpText: 'تاريخ النهاية',
                          );
                          if (b == null) return;
                          refresh(() {
                            customStart = dateOnly(a);
                            customEnd = dateOnly(b);
                          });
                        },
                        icon: const Icon(Icons.date_range),
                        label: const Text('فترة مخصصة'),
                      ),
                      if (customStart != null)
                        TextButton(
                          onPressed: () => refresh(() {
                            customStart = null;
                            customEnd = null;
                          }),
                          child: const Text('عرض كل السحوبات'),
                        ),
                    ],
                  ),
                  if (customStart != null)
                    Text(
                      'الفترة: ${dateText(customStart)} إلى ${dateText(customEnd)}',
                    ),
                  const SizedBox(height: 8),
                  if (rows.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(18),
                        child: Text('لا توجد عمليات ضمن الفترة المحددة.'),
                      ),
                    )
                  else
                    Card(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: ResponsiveDataTable(
                          columns: const [
                            DataColumn(label: Text('التاريخ')),
                            DataColumn(label: Text('المبلغ')),
                            DataColumn(label: Text('البيان')),
                          ],
                          rows: rows
                              .map(
                                (row) => DataRow(
                                  cells: [
                                    DataCell(Text(dateText(rowDate(row)))),
                                    DataCell(Text(money(n(row['amount'])))),
                                    DataCell(
                                      Text((row['note'] ?? '').toString()),
                                    ),
                                  ],
                                ),
                              )
                              .toList(),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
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
                labels: const {
                  'أسبوعية': 'مقارنة أسبوعية',
                  'شهرية': 'مقارنة شهرية',
                },
                decoration: const InputDecoration(
                  labelText: 'نوع المقارنة',
                  border: OutlineInputBorder(),
                ),
                onChanged: (value) {
                  if (value != null) refresh(() => periodType = value);
                },
              ),
              const SizedBox(height: 10),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('اختر تاريخاً من الفترة المطلوبة'),
                subtitle: Text(
                  referenceDate.toIso8601String().substring(0, 10),
                ),
                trailing: const Icon(Icons.calendar_month),
                onTap: () async {
                  final value = await showDatePicker(
                    context: ctx,
                    initialDate: referenceDate,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100),
                  );
                  if (value != null)
                    refresh(() => referenceDate = dateOnly(value));
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, {
                'type': periodType,
                'date': referenceDate,
              }),
              child: const Text('عرض المقارنة'),
            ),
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
    final snapshots =
        data['capitalSnapshots']!.where((row) => rowDate(row) != null).toList()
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
    final withdrawalTotal = withdrawals.fold<double>(
      0,
      (sum, row) => sum + n(row['amount']),
    );
    final periodExpenses = data['expenses']!.where((row) {
      final d = rowDate(row);
      if (d == null) return false;
      final day = dateOnly(d);
      return !day.isBefore(start) && !day.isAfter(end);
    }).toList();
    final damagedExpenses = periodExpenses
        .where(
          (row) =>
              row['isStockIssue'] == true &&
              '${row['name'] ?? ''} ${row['note'] ?? ''}'.contains('تالف'),
        )
        .fold<double>(0, (sum, row) => sum + n(row['amount']));
    final operatingExpenses = periodExpenses
        .where((row) => row['isStockIssue'] != true)
        .fold<double>(0, (sum, row) => sum + n(row['amount']));
    final hasOpening = opening != null;
    final openingCapital = hasOpening ? n(opening['capital']) : 0.0;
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
      'رأس المال السابق (بداية الفترة): ${hasOpening ? money(openingCapital) + ' — لقطة ' + dateOnly(rowDate(opening)!).toIso8601String().substring(0, 10) : 'غير متوفر'}',
      'مقدار التغير: ${capitalChange == null ? 'غير متوفر' : money(capitalChange)}',
      'السحب الشخصي خلال الفترة: ${money(withdrawalTotal)}',
      'المصاريف التشغيلية خلال الفترة: ${money(operatingExpenses)}',
      'مصاريف التالف خلال الفترة: ${money(damagedExpenses)}',
      if (!hasOpening)
        'لا يوجد رصيد محفوظ قبل بداية الفترة؛ ستتوفر المقارنة بعد توفر سجل يومي سابق.',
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
                Text(
                  '$periodLabel: ${start.toIso8601String().substring(0, 10)} إلى ${end.toIso8601String().substring(0, 10)}',
                ),
                if (hasOpening)
                  Text(
                    'تاريخ رأس المال السابق: ${dateOnly(rowDate(opening!)!).toIso8601String().substring(0, 10)}',
                  ),
                const SizedBox(height: 12),
                Table(
                  textDirection: TextDirection.rtl,
                  border: TableBorder.all(color: Colors.black12),
                  columnWidths: const {
                    0: FlexColumnWidth(2),
                    1: FlexColumnWidth(1.5),
                  },
                  children: [
                    const TableRow(
                      children: [
                        Padding(
                          padding: EdgeInsets.all(8),
                          child: Text(
                            'البيان',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        Padding(
                          padding: EdgeInsets.all(8),
                          child: Text(
                            'المبلغ',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                    TableRow(
                      children: [
                        const Padding(
                          padding: EdgeInsets.all(8),
                          child: Text('رصيد المخزون'),
                        ),
                        Padding(
                          padding: EdgeInsets.all(8),
                          child: Text(money(currentInventory)),
                        ),
                      ],
                    ),
                    TableRow(
                      children: [
                        const Padding(
                          padding: EdgeInsets.all(8),
                          child: Text('قيمة الكاش (رصيد الصندوق)'),
                        ),
                        Padding(
                          padding: EdgeInsets.all(8),
                          child: Text(money(currentCash)),
                        ),
                      ],
                    ),
                    TableRow(
                      children: [
                        const Padding(
                          padding: EdgeInsets.all(8),
                          child: Text('الديون لنا'),
                        ),
                        Padding(
                          padding: EdgeInsets.all(8),
                          child: Text(money(currentReceivables)),
                        ),
                      ],
                    ),
                    TableRow(
                      children: [
                        const Padding(
                          padding: EdgeInsets.all(8),
                          child: Text('الديون علينا'),
                        ),
                        Padding(
                          padding: EdgeInsets.all(8),
                          child: Text(money(currentPayables)),
                        ),
                      ],
                    ),
                    TableRow(
                      children: [
                        const Padding(
                          padding: EdgeInsets.all(8),
                          child: Text(
                            'رأس المال الحالي',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        Padding(
                          padding: EdgeInsets.all(8),
                          child: Text(
                            money(currentCapital),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                    TableRow(
                      children: [
                        const Padding(
                          padding: EdgeInsets.all(8),
                          child: Text('رأس المال السابق (بداية الفترة)'),
                        ),
                        Padding(
                          padding: EdgeInsets.all(8),
                          child: Text(
                            hasOpening ? money(openingCapital) : 'غير متوفر',
                          ),
                        ),
                      ],
                    ),
                    TableRow(
                      children: [
                        const Padding(
                          padding: EdgeInsets.all(8),
                          child: Text('مقدار التغير'),
                        ),
                        Padding(
                          padding: EdgeInsets.all(8),
                          child: Text(
                            capitalChange == null
                                ? 'غير متوفر'
                                : money(capitalChange),
                          ),
                        ),
                      ],
                    ),
                    TableRow(
                      children: [
                        const Padding(
                          padding: EdgeInsets.all(8),
                          child: Text('السحب الشخصي خلال الفترة'),
                        ),
                        Padding(
                          padding: EdgeInsets.all(8),
                          child: Text(money(withdrawalTotal)),
                        ),
                      ],
                    ),
                    TableRow(
                      children: [
                        const Padding(
                          padding: EdgeInsets.all(8),
                          child: Text('المصاريف التشغيلية خلال الفترة'),
                        ),
                        Padding(
                          padding: EdgeInsets.all(8),
                          child: Text(money(operatingExpenses)),
                        ),
                      ],
                    ),
                    TableRow(
                      children: [
                        const Padding(
                          padding: EdgeInsets.all(8),
                          child: Text('مصاريف التالف خلال الفترة'),
                        ),
                        Padding(
                          padding: EdgeInsets.all(8),
                          child: Text(money(damagedExpenses)),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text(
                  'السحب الشخصي بند توضيحي ولا يُخصم مرة ثانية من رأس المال.',
                ),
                if (!hasOpening)
                  const Padding(
                    padding: EdgeInsets.only(top: 10),
                    child: Text(
                      'تنبيه: لا توجد لقطة رأس مال محفوظة قبل بداية الفترة؛ لا يخمّن التطبيق رصيداً تاريخياً غير مسجل.',
                      style: TextStyle(color: Colors.deepOrange),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إغلاق'),
          ),
          FilledButton.icon(
            onPressed: () => printPdfReport(title, lines, start, end),
            icon: const Icon(Icons.print),
            label: const Text('طباعة / PDF'),
          ),
        ],
      ),
    );
  }

  Future<void> _showStockItemMovementHistory(String name, String type) async {
    final item = findItem(name, type);
    final baseUnit = item?['unit']?.toString() ?? 'وحدة';
    final events = <Map<String, dynamic>>[];
    void addEvent(
      Map<String, dynamic> row,
      String kind,
      double incoming,
      double outgoing,
      double cost,
      String reference,
      String note,
    ) {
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
      final cost = n(row['price']) > 0
          ? n(row['price'])
          : (quantity > 0 ? n(row['total']) / quantity : 0.0);
      addEvent(
        row,
        'شراء',
        quantity,
        0.0,
        cost.toDouble(),
        (row['invoiceId'] ?? row['purchaseId'] ?? '—').toString(),
        'فاتورة شراء',
      );
    }
    for (final row in data['sales']!) {
      if (row['name'] == name && normalizeType(row['type']) == type) {
        final quantity = n(row['baseQuantity'] ?? row['quantity']);
        final cost = n(row['unitCost']) > 0
            ? n(row['unitCost'])
            : unitCost(name, type);
        addEvent(
          row,
          'بيع',
          0,
          quantity,
          cost,
          (row['invoiceId'] ?? row['saleId'] ?? '—').toString(),
          'فاتورة بيع',
        );
      }
    }
    for (final row in data['stockIssues']!) {
      if (row['name'] != name || normalizeType(row['type']) != type) continue;
      final quantity = n(row['baseQuantity'] ?? row['quantity']);
      addEvent(
        row,
        row['reason']?.toString() == 'هدر/تالف' ? 'هدر/تالف' : 'صرف',
        0,
        quantity,
        n(row['unitCost']),
        (row['issueId'] ?? '—').toString(),
        (row['note'] ?? row['reason'] ?? '').toString(),
      );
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

    events.sort(
      (a, b) => (a['date'] as DateTime).compareTo(b['date'] as DateTime),
    );
    final net = events.fold<double>(
      0,
      (sum, e) => sum + n(e['incoming']) - n(e['outgoing']),
    );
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
      ...rows.map(
        (r) =>
            '${(r['date'] as DateTime).toIso8601String().substring(0, 16)} — ${r['kind']} — وارد ${n(r['incoming']).toStringAsFixed(3)} — صادر ${n(r['outgoing']).toStringAsFixed(3)} — الرصيد ${n(r['balance']).toStringAsFixed(3)} — تكلفة الوحدة ${money(n(r['cost']))} — ${r['reference']} — ${r['note']}',
      ),
    ];
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(
            title: Text('حركة $name'),
            actions: [
              IconButton(
                tooltip: 'طباعة / PDF',
                icon: const Icon(Icons.picture_as_pdf_outlined),
                onPressed: () => printPdfReport(
                  'سجل حركة $name',
                  lines,
                  rows.isEmpty
                      ? dateOnly(DateTime.now())
                      : dateOnly(rows.first['date'] as DateTime),
                  dateOnly(DateTime.now()),
                ),
              ),
            ],
          ),
          body: Column(
            children: [
              Card(
                margin: const EdgeInsets.all(10),
                child: ListTile(
                  title: Text('$name • $type'),
                  subtitle: Text('الوحدة الأساسية: $baseUnit'),
                  trailing: Text(
                    '${stock(name, type).toStringAsFixed(3)} $baseUnit',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              Expanded(
                child: rows.isEmpty
                    ? const Center(
                        child: Text('لا توجد حركات مسجلة لهذا الصنف.'),
                      )
                    : SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: SingleChildScrollView(
                          child: ResponsiveDataTable(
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
                            rows: rows
                                .map(
                                  (r) => DataRow(
                                    cells: [
                                      DataCell(
                                        Text(
                                          (r['date'] as DateTime)
                                              .toIso8601String()
                                              .substring(0, 16),
                                        ),
                                      ),
                                      DataCell(Text(r['kind'].toString())),
                                      DataCell(Text(r['reference'].toString())),
                                      DataCell(
                                        Text(
                                          n(r['incoming']).toStringAsFixed(3),
                                        ),
                                      ),
                                      DataCell(
                                        Text(
                                          n(r['outgoing']).toStringAsFixed(3),
                                        ),
                                      ),
                                      DataCell(
                                        Text(
                                          n(r['balance']).toStringAsFixed(3),
                                        ),
                                      ),
                                      DataCell(Text(money(n(r['cost'])))),
                                      DataCell(
                                        Text(
                                          money(
                                            (n(r['incoming']) +
                                                    n(r['outgoing'])) *
                                                n(r['cost']),
                                          ),
                                        ),
                                      ),
                                      DataCell(Text(r['note'].toString())),
                                    ],
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openSalesPeriodDetails(
    String title,
    DateTime start,
    DateTime end,
  ) async {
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
    String dateText(Map<String, dynamic> row) =>
        rowDate(row)?.toIso8601String().substring(0, 16) ?? '';
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (pageContext) => StatefulBuilder(
          builder: (pageContext, refresh) {
            final rows = allRows.where((row) {
              final name = (row['name'] ?? '').toString().toLowerCase();
              final customer = (row['customer'] ?? row['party'] ?? '')
                  .toString()
                  .toLowerCase();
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
                  case 'name':
                    return (row['name'] ?? '').toString();
                  case 'qty':
                    return n(row['quantity']);
                  case 'total':
                    return n(row['total']);
                  case 'customer':
                    return (row['customer'] ?? row['party'] ?? '').toString();
                  case 'payment':
                    return (row['payment'] ?? '').toString();
                  default:
                    return rowDate(row) ?? DateTime(2000);
                }
              }

              final x = value(a), y = value(b);
              final result = x is DateTime && y is DateTime
                  ? x.compareTo(y)
                  : x is num && y is num
                  ? x.compareTo(y)
                  : x.toString().compareTo(y.toString());
              return sortAscending ? result : -result;
            }

            rows.sort(compareRows);
            final periodTotal = allRows.fold<double>(
              0,
              (sum, row) => sum + salesNetRowTotal(row),
            );
            final filteredTotal = rows.fold<double>(
              0,
              (sum, row) => sum + salesNetRowTotal(row),
            );
            final cashTotal = rows
                .where((row) => row['payment'] != 'آجل')
                .fold<double>(0, (sum, row) => sum + salesNetRowTotal(row));
            final creditTotal = rows
                .where((row) => row['payment'] == 'آجل')
                .fold<double>(0, (sum, row) => sum + salesNetRowTotal(row));
            final lines = <String>[
              'إجمالي مبيعات الفترة: ${money(periodTotal)}',
              'إجمالي النتائج بعد التصفية: ${money(filteredTotal)}',
              'المبيعات النقدية ضمن النتائج: ${money(cashTotal)}',
              'المبيعات الآجلة: ${money(creditTotal)}',
              'عدد بنود الفواتير: ${rows.length}',
              ...rows.map(
                (row) =>
                    '${dateText(row)} — ${row['name'] ?? 'صنف'} — ${n(row['quantity']).toStringAsFixed(2)} ${row['unit'] ?? ''} — ${money(n(row['total']))} — ${row['customer'] ?? row['party'] ?? 'زبون نقدي'} — ${row['payment'] ?? ''}',
              ),
            ];
            void sortBy(String key) => refresh(() {
              if (sortKey == key) {
                sortAscending = !sortAscending;
              } else {
                sortKey = key;
                sortAscending = true;
              }
            });
            return Scaffold(
              appBar: AppBar(
                title: Text(title),
                actions: [
                  IconButton(
                    tooltip: 'تصدير Excel',
                    icon: const Icon(Icons.table_view_outlined),
                    onPressed: () => exportReportExcel(title, lines),
                  ),
                  IconButton(
                    tooltip: 'طباعة / PDF',
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    onPressed: () => printPdfReport(title, lines, start, end),
                  ),
                ],
              ),
              body: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'إجمالي مبيعات الفترة: ${money(periodTotal)}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            'إجمالي النتائج بعد التصفية: ${money(filteredTotal)}',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 18,
                              color: Colors.teal,
                            ),
                          ),
                          const Divider(height: 16),
                          Text(
                            'المبيعات النقدية ضمن النتائج: ${money(cashTotal)}',
                          ),
                          Text('المبيعات الآجلة: ${money(creditTotal)}'),
                          Text('عدد بنود الفواتير: ${rows.length}'),
                        ],
                      ),
                    ),
                  ),
                  TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      labelText: 'بحث باسم المادة',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (v) => refresh(() => itemSearch = v),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.person_search),
                      labelText: 'بحث باسم الزبون',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (v) => refresh(() => customerSearch = v),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: paymentFilter,
                    decoration: const InputDecoration(
                      labelText: 'نوع الدفع',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: const ['الكل', 'نقدي', 'آجل']
                        .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) refresh(() => paymentFilter = v);
                    },
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: salesTypeFilter,
                    decoration: const InputDecoration(
                      labelText: 'تصفية حسب نوع المادة',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: ['الكل', ...types]
                        .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) refresh(() => salesTypeFilter = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  if (rows.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(20),
                      child: Text('لا توجد فواتير مطابقة للفلاتر المحددة.'),
                    )
                  else
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: ResponsiveDataTable(
                        sortColumnIndex: const [
                          'date',
                          'name',
                          'qty',
                          'total',
                          'customer',
                          'payment',
                        ].indexOf(sortKey),
                        sortAscending: sortAscending,
                        columns: [
                          DataColumn(
                            label: const Text('التاريخ'),
                            onSort: (_, __) => sortBy('date'),
                          ),
                          DataColumn(
                            label: const Text('المادة'),
                            onSort: (_, __) => sortBy('name'),
                          ),
                          DataColumn(
                            label: const Text('الكمية'),
                            onSort: (_, __) => sortBy('qty'),
                          ),
                          DataColumn(
                            label: const Text('الإجمالي'),
                            onSort: (_, __) => sortBy('total'),
                          ),
                          DataColumn(
                            label: const Text('الزبون'),
                            onSort: (_, __) => sortBy('customer'),
                          ),
                          DataColumn(
                            label: const Text('الدفع'),
                            onSort: (_, __) => sortBy('payment'),
                          ),
                        ],
                        rows: rows
                            .map(
                              (row) => DataRow(
                                cells: [
                                  DataCell(Text(dateText(row))),
                                  DataCell(
                                    Text((row['name'] ?? 'صنف').toString()),
                                  ),
                                  DataCell(
                                    Text(
                                      '${n(row['quantity']).toStringAsFixed(2)} ${row['unit'] ?? ''}',
                                    ),
                                  ),
                                  DataCell(Text(money(n(row['total'])))),
                                  DataCell(
                                    Text(
                                      (row['customer'] ??
                                              row['party'] ??
                                              'زبون نقدي')
                                          .toString(),
                                    ),
                                  ),
                                  DataCell(
                                    Text((row['payment'] ?? 'نقدي').toString()),
                                  ),
                                ],
                              ),
                            )
                            .toList(),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> showSalesOverviewReport() async {
    DateTime selectedDay = dateOnly(DateTime.now());
    DateTime rangeStart = dateOnly(DateTime.now());
    DateTime rangeEnd = dateOnly(DateTime.now());
    double totalFor(DateTime start, DateTime end) => data['sales']!
        .where((row) {
          final date = rowDate(row);
          if (date == null) return false;
          final day = dateOnly(date);
          return !day.isBefore(dateOnly(start)) && !day.isAfter(dateOnly(end));
        })
        .fold<double>(0, (sum, row) => sum + n(row['total']));
    final now = dateOnly(DateTime.now());
    final weekStart = weekStartFor(now);
    final monthStart = DateTime(now.year, now.month, 1);
    final monthEnd = DateTime(now.year, now.month + 1, 0);
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (pageContext) => StatefulBuilder(
          builder: (pageContext, refresh) => Scaffold(
            appBar: AppBar(title: const Text('تقرير المبيعات')),
            body: ListView(
              padding: const EdgeInsets.all(14),
              children: [
                heading(
                  'ملخص المبيعات',
                  'اضغط على إجمالي أي فترة لعرض تفاصيل الفواتير',
                ),
                Card(
                  child: ListTile(
                    title: const Text('مبيعات اليوم'),
                    subtitle: Text(now.toIso8601String().substring(0, 10)),
                    trailing: Text(
                      money(totalFor(now, now)),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    onTap: () => _openSalesPeriodDetails(
                      'تفاصيل مبيعات اليوم',
                      now,
                      now,
                    ),
                  ),
                ),
                Card(
                  child: ListTile(
                    title: const Text('مبيعات الأسبوع'),
                    subtitle: Text(
                      '${weekStart.toIso8601String().substring(0, 10)} إلى ${now.toIso8601String().substring(0, 10)}',
                    ),
                    trailing: Text(
                      money(totalFor(weekStart, now)),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    onTap: () => _openSalesPeriodDetails(
                      'تفاصيل مبيعات الأسبوع',
                      weekStart,
                      now,
                    ),
                  ),
                ),
                Card(
                  child: ListTile(
                    title: const Text('مبيعات الشهر'),
                    subtitle: Text(
                      '${monthStart.toIso8601String().substring(0, 10)} إلى ${monthEnd.toIso8601String().substring(0, 10)}',
                    ),
                    trailing: Text(
                      money(totalFor(monthStart, monthEnd)),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    onTap: () => _openSalesPeriodDetails(
                      'تفاصيل مبيعات الشهر',
                      monthStart,
                      monthEnd,
                    ),
                  ),
                ),
                const Divider(height: 30),
                heading(
                  'مبيعات يوم آخر',
                  'اختر يوماً من التقويم لعرض إجمالي مبيعاته',
                ),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.calendar_month),
                    title: const Text('اختيار يوم آخر'),
                    subtitle: Text(
                      selectedDay.toIso8601String().substring(0, 10),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: pageContext,
                        initialDate: selectedDay,
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                      );
                      if (picked != null)
                        refresh(() => selectedDay = dateOnly(picked));
                    },
                  ),
                ),
                Card(
                  child: ListTile(
                    title: const Text('إجمالي مبيعات اليوم المحدد'),
                    trailing: Text(
                      money(totalFor(selectedDay, selectedDay)),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    onTap: () => _openSalesPeriodDetails(
                      'تفاصيل مبيعات ${selectedDay.toIso8601String().substring(0, 10)}',
                      selectedDay,
                      selectedDay,
                    ),
                  ),
                ),
                const Divider(height: 30),
                heading(
                  'تحديد فترة زمنية',
                  'اختر تاريخ البداية والنهاية ثم اضغط على الإجمالي لفتح الفواتير',
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () async {
                        final d = await showDatePicker(
                          context: pageContext,
                          initialDate: rangeStart,
                          firstDate: DateTime(2000),
                          lastDate: DateTime(2100),
                          helpText: 'من تاريخ',
                        );
                        if (d != null)
                          refresh(() {
                            rangeStart = dateOnly(d);
                            if (rangeEnd.isBefore(rangeStart))
                              rangeEnd = rangeStart;
                          });
                      },
                      icon: const Icon(Icons.calendar_today),
                      label: Text(
                        'من: ${rangeStart.toIso8601String().substring(0, 10)}',
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final d = await showDatePicker(
                          context: pageContext,
                          initialDate: rangeEnd,
                          firstDate: rangeStart,
                          lastDate: DateTime(2100),
                          helpText: 'إلى تاريخ',
                        );
                        if (d != null) refresh(() => rangeEnd = dateOnly(d));
                      },
                      icon: const Icon(Icons.event),
                      label: Text(
                        'إلى: ${rangeEnd.toIso8601String().substring(0, 10)}',
                      ),
                    ),
                  ],
                ),
                Card(
                  child: ListTile(
                    title: const Text('إجمالي مبيعات الفترة المحددة'),
                    subtitle: Text(
                      '${rangeStart.toIso8601String().substring(0, 10)} إلى ${rangeEnd.toIso8601String().substring(0, 10)}',
                    ),
                    trailing: Text(
                      money(totalFor(rangeStart, rangeEnd)),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    onTap: () => _openSalesPeriodDetails(
                      'تفاصيل مبيعات الفترة المحددة',
                      rangeStart,
                      rangeEnd,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> showPurchasesExpensesChooser(String title) async {
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (pageContext) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              heading(title, 'اختر نوع التقرير الذي تريد عرضه'),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.shopping_bag_outlined),
                  title: const Text('المشتريات'),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () {
                    Navigator.pop(pageContext);
                    openReport('purchaseItems', 'تقرير المشتريات');
                  },
                ),
              ),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.receipt_long),
                  title: const Text('المصاريف'),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () {
                    Navigator.pop(pageContext);
                    openReport('expensesOnly', 'تقرير المصاريف');
                  },
                ),
              ),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.person_remove_alt_1),
                  title: const Text('السحوبات الشخصية'),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () {
                    Navigator.pop(pageContext);
                    showWithdrawalsReport('تقرير السحوبات الشخصية');
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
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
    final change = previousCapital == null
        ? null
        : operatingCapital - previousCapital;
    final weeklyWithdrawals = data['cashMovements']!
        .where((row) {
          final date = rowDate(row);
          if (row['type'] != 'سحب شخصي' || date == null) return false;
          final day = dateOnly(date);
          return !day.isBefore(weekStart) && !day.isAfter(now);
        })
        .fold<double>(0, (sum, row) => sum + n(row['amount']));
    final weeklyOperatingExpenses = data['expenses']!
        .where((row) {
          final d = rowDate(row);
          if (d == null) return false;
          final day = dateOnly(d);
          return !day.isBefore(weekStart) &&
              !day.isAfter(now) &&
              row['isStockIssue'] != true;
        })
        .fold<double>(0, (sum, row) => sum + n(row['amount']));
    final weeklyDamagedExpenses = data['expenses']!
        .where((row) {
          final d = rowDate(row);
          if (d == null) return false;
          final day = dateOnly(d);
          final category = '${row['name'] ?? ''} ${row['note'] ?? ''}';
          return !day.isBefore(weekStart) &&
              !day.isAfter(now) &&
              row['isStockIssue'] == true &&
              category.contains('تالف');
        })
        .fold<double>(0, (sum, row) => sum + n(row['amount']));
    final values = <(String, String)>[
      ('رصيد الصندوق', money(cashBalance)),
      ('قيمة المخزون', money(currentStockValue)),
      ('ديون لنا', money(receivables)),
      ('ديون علينا', money(payables)),
      ('إجمالي رأس المال', money(operatingCapital)),
      (
        'رأس مال الأسبوع الماضي',
        previousCapital == null ? 'غير متوفر' : money(previousCapital),
      ),
      ('مقدار التغير', change == null ? 'غير متوفر' : money(change)),
      ('السحوبات الشخصية خلال هذا الأسبوع', money(weeklyWithdrawals)),
      ('المصاريف التشغيلية خلال هذا الأسبوع', money(weeklyOperatingExpenses)),
      ('مصاريف التالف خلال هذا الأسبوع', money(weeklyDamagedExpenses)),
    ];
    final lines = <String>[
      'تقرير رأس المال',
      ...values.map((entry) => '${entry.$1}: ${entry.$2}'),
    ];
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (pageContext) => Scaffold(
          appBar: AppBar(
            title: Text(title),
            actions: [
              IconButton(
                tooltip: 'طباعة / PDF',
                icon: const Icon(Icons.picture_as_pdf_outlined),
                onPressed: () => printPdfReport(title, lines, weekStart, now),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              heading(
                'ملخص رأس المال',
                'القيم الحالية حتى ${now.toIso8601String().substring(0, 10)}',
              ),
              ...values.map(
                (entry) => Card(
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  child: ListTile(
                    title: Text(entry.$1),
                    trailing: Text(
                      entry.$2,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ),
              if (previous == null)
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text(
                    'لا توجد لقطة محفوظة من الأسبوع الماضي؛ ستظهر المقارنة بعد توفر سجل سابق.',
                    style: TextStyle(color: Colors.deepOrange),
                  ),
                ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () =>
                    showCapitalComparisonReport('تقرير مقارنة رأس المال'),
                icon: const Icon(Icons.compare_arrows),
                label: const Text('مقارنة رأس المال'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> openReport(String id, String title) async {
    if (!hasPagePermission(11)) {
      msg('ليس لديك صلاحية لعرض التقارير.');
      return;
    }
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
    final earliestSaleDate = data['sales']!
        .map(rowDate)
        .whereType<DateTime>()
        .map(dateOnly)
        .fold<DateTime?>(
          null,
          (earliest, date) =>
              earliest == null || date.isBefore(earliest) ? date : earliest,
        );
    DateTime start = id == 'profit' ? (earliestSaleDate ?? today) : today;
    DateTime end = today;
    String period = 'اليوم';
    final chosen = (id == 'profit' || id == 'inventory')
        ? <String, dynamic>{'start': start, 'end': end}
        : await showDialog<Map<String, dynamic>>(
            context: context,
            builder: (ctx) => StatefulBuilder(
              builder: (ctx, refresh) => AlertDialog(
                title: Text(title),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    searchableDropdownField(
                      value: period,
                      options: const [
                        'اليوم',
                        'هذا الأسبوع',
                        'هذا الشهر',
                        'فترة مخصصة',
                      ],
                      decoration: const InputDecoration(
                        labelText: 'الفترة الزمنية',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (v) async {
                        if (v == null) return;
                        if (v == 'فترة مخصصة') {
                          final a = await showDatePicker(
                            context: ctx,
                            initialDate: start,
                            firstDate: DateTime(2000),
                            lastDate: DateTime(2100),
                            helpText: 'تاريخ البداية',
                          );
                          if (a == null) return;
                          final b = await showDatePicker(
                            context: ctx,
                            initialDate: end.isBefore(a) ? a : end,
                            firstDate: a,
                            lastDate: DateTime(2100),
                            helpText: 'تاريخ النهاية',
                          );
                          if (b == null) return;
                          refresh(() {
                            period = v;
                            start = dateOnly(a);
                            end = dateOnly(b);
                          });
                          return;
                        }
                        refresh(() {
                          period = v;
                          final now = dateOnly(DateTime.now());
                          if (v == 'اليوم') {
                            start = now;
                            end = now;
                          } else if (v == 'هذا الأسبوع') {
                            start = weekStartFor(now);
                            end = now;
                          } else {
                            start = DateTime(now.year, now.month, 1);
                            end = DateTime(now.year, now.month + 1, 0);
                          }
                        });
                      },
                    ),
                    if (period == 'فترة مخصصة')
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(
                          'من ${start.toIso8601String().substring(0, 10)} إلى ${end.toIso8601String().substring(0, 10)}',
                        ),
                      ),
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('إلغاء'),
                  ),
                  FilledButton(
                    onPressed: () =>
                        Navigator.pop(ctx, {'start': start, 'end': end}),
                    child: const Text('عرض التقرير'),
                  ),
                ],
              ),
            ),
          );
    if (chosen == null) return;
    start = chosen['start'];
    end = chosen['end'];
    if (!mounted) return;
    String inventorySearch = '';
    String purchaseSearch = '';
    String purchasePaymentFilter = 'الكل';
    String purchaseTypeFilter = 'الكل';
    String expenseSearch = '';
    String expensePaymentFilter = 'الكل';
    String profitTypeFilter = 'الكل';
    String profitSearch = '';
    String reportSortKey = '';
    bool reportSortAscending = true;
    final List<Map<String, dynamic>> reportSortRules = [];
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (reportContext) => StatefulBuilder(
          builder: (reportContext, refreshReport) {
            final lines = reportLines(id, start, end);
            final profitSalesRows = data['sales']!.where((row) {
              final date = rowDate(row);
              if (date == null) return false;
              final day = dateOnly(date);
              return !day.isBefore(dateOnly(start)) &&
                  !day.isAfter(dateOnly(end));
            }).toList();
            final purchasePeriodRows = data['purchases']!.where((row) {
              final date = rowDate(row);
              if (date == null) return false;
              final day = dateOnly(date);
              return !day.isBefore(dateOnly(start)) &&
                  !day.isAfter(dateOnly(end));
            }).toList();
            final purchaseRows = purchasePeriodRows.where((row) {
              final query = purchaseSearch.trim().toLowerCase();
              final searchable =
                  '${row['name'] ?? ''} ${row['type'] ?? ''} ${row['supplier'] ?? row['party'] ?? ''} ${row['note'] ?? ''}'
                      .toLowerCase();
              return searchable.contains(query) &&
                  (purchasePaymentFilter == 'الكل' ||
                      (row['payment'] ?? 'نقدي') == purchasePaymentFilter) &&
                  (purchaseTypeFilter == 'الكل' ||
                      normalizeType(row['type']) == purchaseTypeFilter);
            }).toList();
            final expenseRows = data['expenses']!.where((row) {
              final date = rowDate(row);
              if (date == null) return false;
              final day = dateOnly(date);
              if (day.isBefore(dateOnly(start)) || day.isAfter(dateOnly(end)))
                return false;
              final query = expenseSearch.trim().toLowerCase();
              final searchable =
                  '${row['name'] ?? ''} ${row['note'] ?? ''} ${row['supplier'] ?? row['party'] ?? ''}'
                      .toLowerCase();
              return searchable.contains(query) &&
                  (expensePaymentFilter == 'الكل' ||
                      (row['payment'] ?? 'نقدي') == expensePaymentFilter);
            }).toList();
            double estimatedSalesRowCost(Map<String, dynamic> row) {
              final name = (row['name'] ?? 'صنف').toString();
              var cost =
                  n(row['quantity']) *
                  unitCost(name, normalizeType(row['type']));
              return cost;
            }

            final profitGroupedRows = <String, Map<String, dynamic>>{};
            final filteredProfitSalesRows = profitSalesRows
                .where(
                  (row) =>
                      profitTypeFilter == 'الكل' ||
                      normalizeType(row['type']) == profitTypeFilter,
                )
                .toList();
            for (final row in filteredProfitSalesRows) {
              final name = (row['name'] ?? 'صنف').toString();
              final type = normalizeType(row['type']);
              final groupKey = '$name\u0000$type';
              final entry = profitGroupedRows.putIfAbsent(
                groupKey,
                () => {
                  'name': name,
                  'type': type,
                  'quantity': 0.0,
                  'sales': 0.0,
                  'cost': 0.0,
                },
              );
              entry['quantity'] =
                  (entry['quantity'] as double) + n(row['quantity']);
              entry['sales'] = (entry['sales'] as double) + salesNetRowTotal(row);
              entry['cost'] =
                  (entry['cost'] as double) + estimatedSalesRowCost(row);
            }
            final profitRows = profitGroupedRows.entries.toList();
            final filteredEstimatedProfit =
                profitRows.fold<double>(
                  0,
                  (sum, entry) =>
                      sum +
                      (entry.value['sales'] as double) -
                      (entry.value['cost'] as double),
                ) -
                periodSum('expenses', 'amount', start, end);
            final bestGroupedRows = <String, Map<String, double>>{};
            for (final row in profitSalesRows) {
              final name = (row['name'] ?? 'صنف').toString();
              final entry = bestGroupedRows.putIfAbsent(
                name,
                () => {'quantity': 0, 'sales': 0},
              );
              entry['quantity'] = entry['quantity']! + n(row['quantity']);
              entry['sales'] = entry['sales']! + salesNetRowTotal(row);
            }
            final bestRows = bestGroupedRows.entries.toList()
              ..sort(
                (a, b) => b.value['quantity']!.compareTo(a.value['quantity']!),
              );
            int compareSortValues(dynamic a, dynamic b) {
              if (a is num && b is num) return a.compareTo(b);
              return a.toString().toLowerCase().compareTo(
                b.toString().toLowerCase(),
              );
            }

            void changeReportSort(String key) {
              refreshReport(() {
                final index = reportSortRules.indexWhere(
                  (rule) => rule['key'] == key,
                );
                if (index >= 0) {
                  reportSortRules[index]['ascending'] =
                      !(reportSortRules[index]['ascending'] as bool);
                } else {
                  reportSortRules.add({'key': key, 'ascending': true});
                }
                reportSortKey = reportSortRules.isEmpty
                    ? ''
                    : reportSortRules.first['key'] as String;
                reportSortAscending = reportSortRules.isEmpty
                    ? true
                    : reportSortRules.first['ascending'] as bool;
              });
            }

            List<Map<String, dynamic>> sortRulesFor(String prefix) =>
                reportSortRules
                    .where((rule) => (rule['key'] as String).startsWith(prefix))
                    .toList();
            int compareByRules(
              List<Map<String, dynamic>> rules,
              dynamic Function(String key, dynamic row) valueOf,
              dynamic a,
              dynamic b,
            ) {
              for (final rule in rules) {
                final result = compareSortValues(
                  valueOf(rule['key'] as String, a),
                  valueOf(rule['key'] as String, b),
                );
                if (result != 0)
                  return (rule['ascending'] as bool) ? result : -result;
              }
              return 0;
            }

            // عرّف دوال الفرز قبل أول استخدام لها داخل builder؛ Dart لا يرفع
            // تعريف الدالة المحلية إلى ما قبل موضعها.
            final bestRules = sortRulesFor('best_');
            if (bestRules.isNotEmpty) {
              bestRows.sort(
                (a, b) => compareByRules(
                  bestRules,
                  (key, raw) {
                    final entry = raw as MapEntry<String, Map<String, double>>;
                    switch (key) {
                      case 'best_name':
                        return entry.key;
                      case 'best_sales':
                        return entry.value['sales']!;
                      default:
                        return entry.value['quantity']!;
                    }
                  },
                  a,
                  b,
                ),
              );
            }
            final profitRules = sortRulesFor('profit_');
            if (profitRules.isNotEmpty) {
              profitRows.sort(
                (a, b) => compareByRules(
                  profitRules,
                  (key, row) {
                    final entry = row as MapEntry<String, Map<String, dynamic>>;
                    switch (key) {
                      case 'profit_name':
                        return entry.value['name'];
                      case 'profit_type':
                        return entry.value['type'];
                      case 'profit_qty':
                        return entry.value['quantity'];
                      case 'profit_sales':
                        return entry.value['sales'];
                      case 'profit_unitcost':
                        return entry.value['quantity'] > 0
                            ? entry.value['cost'] / entry.value['quantity']
                            : 0.0;
                      case 'profit_cost':
                        return entry.value['cost'];
                      case 'profit_estimated':
                        return entry.value['sales'] - entry.value['cost'];
                      default:
                        return entry.value['sales'] - entry.value['cost'];
                    }
                  },
                  a,
                  b,
                ),
              );
            }
            final allInventoryRows = stockItems.toList();
            final inventoryRows = allInventoryRows
                .where(
                  (item) => item['name'].toString().toLowerCase().contains(
                    inventorySearch.trim().toLowerCase(),
                  ),
                )
                .toList();
            int compareReportRows(
              Map<String, dynamic> a,
              Map<String, dynamic> b,
              String key,
            ) {
              dynamic value(Map<String, dynamic> row) {
                switch (key) {
                  case 'buy_name':
                  case 'exp_name':
                    return (row['name'] ?? '').toString();
                  case 'buy_type':
                    return (row['type'] ?? '').toString();
                  case 'buy_qty':
                    return n(row['quantity']);
                  case 'buy_total':
                    return n(row['total']);
                  case 'buy_payment':
                  case 'exp_payment':
                    return (row['payment'] ?? '').toString();
                  case 'exp_amount':
                    return n(row['amount']);
                  default:
                    return rowDate(row) ?? DateTime(2000);
                }
              }

              final x = value(a), y = value(b);
              final result = x is DateTime && y is DateTime
                  ? x.compareTo(y)
                  : x is num && y is num
                  ? x.compareTo(y)
                  : x.toString().compareTo(y.toString());
              return reportSortAscending ? result : -result;
            }

            if (reportSortKey.startsWith('buy_'))
              purchaseRows.sort(
                (a, b) => compareReportRows(a, b, reportSortKey),
              );
            if (reportSortKey.startsWith('exp_'))
              expenseRows.sort(
                (a, b) => compareReportRows(a, b, reportSortKey),
              );
            final cashRows = _cashLedgerRows(start, end);
            final cashFilteredIncoming = cashRows.fold<double>(
              0,
              (sum, row) => sum + n(row['incoming']),
            );
            final cashFilteredOutgoing = cashRows.fold<double>(
              0,
              (sum, row) => sum + n(row['outgoing']),
            );
            final cashOpeningLine = lines.firstWhere(
              (line) => line.startsWith('رصيد بداية الفترة:'),
              orElse: () => 'رصيد بداية الفترة: —',
            );
            final cashClosingLine = lines.firstWhere(
              (line) => line.startsWith('رصيد نهاية الفترة:'),
              orElse: () => 'رصيد نهاية الفترة: —',
            );
            final reportOutputLines = <String>[
              ...lines.where(
                (line) =>
                    (id != 'cash' ||
                        (!line.contains(' — مقبوض: ') &&
                            !line.contains(' — مدفوع: ') &&
                            !line.startsWith('رصيد بداية الفترة:') &&
                            !line.startsWith('إجمالي المقبوضات') &&
                            !line.startsWith('إجمالي المدفوعات') &&
                            !line.startsWith('رصيد نهاية الفترة:'))) &&
                    (id != 'inventory' || !line.contains(' — القيمة:')) &&
                    (id != 'profit' || !line.contains(' — كمية ')),
              ),
              if (id == 'inventory')
                ...allInventoryRows.map((item) {
                  final name = item['name'].toString();
                  final type = normalizeType(item['type']);
                  final qty = stock(name, type);
                  final cost = unitCost(name, type);
                  final status = qty <= 0.000001 ? 'نافد' : 'متوفر';
                  return '$name ($type): ${qty.toStringAsFixed(2)} ${item['unit'] ?? ''} — القيمة: ${money(qty * cost)} — الحالة: $status';
                }),
              if (id == 'cash') ...[
                cashOpeningLine,
                'إجمالي المقبوضات: ${money(cashFilteredIncoming)}',
                'إجمالي المدفوعات: ${money(cashFilteredOutgoing)}',
                cashClosingLine,
                ...cashRows.map(
                  (r) =>
                      '${r['date']} — ${r['type']} — ${r['note']} — ${r['party']} — مقبوض: ${money(r['incoming'] as double)} — مدفوع: ${money(r['outgoing'] as double)} — الرصيد: ${money(r['balance'] as double)}',
                ),
              ],
              if (id == 'profit')
                ...profitRows.map(
                  (entry) =>
                      '${entry.value['name']} — النوع: ${entry.value['type']} — الكمية المباعة: ${entry.value['quantity'].toStringAsFixed(2)} — إجمالي المبيعات: ${money(entry.value['sales'])} — متوسط تكلفة المادة للوحدة: ${money(entry.value['quantity'] > 0 ? entry.value['cost'] / entry.value['quantity'] : 0)} — تكلفة المواد: ${money(entry.value['cost'])} — الربح التقديري: ${money(entry.value['sales'] - entry.value['cost'])}',
                ),
              if (id == 'profit')
                ...data['expenses']!
                    .where((row) {
                      final d = rowDate(row);
                      if (d == null) return false;
                      final day = dateOnly(d);
                      return !day.isBefore(dateOnly(start)) &&
                          !day.isAfter(dateOnly(end));
                    })
                    .map(
                      (row) =>
                          'مصروف — ${rowDate(row)?.toIso8601String().substring(0, 10) ?? ''} — ${row['name'] ?? row['category'] ?? 'مصروف'} — ${money(n(row['amount']))} — ${row['note'] ?? ''}',
                    ),
              if (id == 'best')
                ...bestRows.asMap().entries.map(
                  (entry) =>
                      '${entry.key + 1} — ${entry.value.key} — الكمية المباعة: ${entry.value.value['quantity']!.toStringAsFixed(2)} — إجمالي المبيعات: ${money(entry.value.value['sales']!)}',
                ),
            ];
            Future<void> chooseReportDate(bool isStart) async {
              final picked = await showDatePicker(
                context: reportContext,
                initialDate: isStart ? start : end,
                firstDate: DateTime(2000),
                lastDate: DateTime(2100),
                helpText: isStart
                    ? 'تاريخ بداية التقرير'
                    : 'تاريخ نهاية التقرير',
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
                  IconButton(
                    tooltip: 'تصدير Excel',
                    icon: const Icon(Icons.table_view_outlined),
                    onPressed: () =>
                        exportReportExcel(title, reportOutputLines),
                  ),
                  IconButton(
                    tooltip: 'طباعة / PDF',
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    onPressed: () =>
                        printPdfReport(title, reportOutputLines, start, end),
                  ),
                ],
              ),
              body: SafeArea(
                child: ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    if (id != 'inventory')
                      Card(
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
                                label: Text(
                                  'من: ${start.toIso8601String().substring(0, 10)}',
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => chooseReportDate(false),
                                icon: const Icon(Icons.event),
                                label: Text(
                                  'إلى: ${end.toIso8601String().substring(0, 10)}',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    const SizedBox(height: 8),
                    if (id == 'best')
                      const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 3,
                        ),
                        child: Text(
                          'للفرز متعدد المستويات: اضغط عناوين الأعمدة بالترتيب الذي تريده؛ العمود الأول هو الأساسي، وما بعده معايير فرعية. اضغط العنوان مرة أخرى لعكس اتجاهه.',
                          style: TextStyle(fontSize: 12, color: Colors.black54),
                        ),
                      ),
                    if (!const ['inventory', 'cash', 'profit'].contains(id) &&
                        reportSortRules.any(
                          (rule) => (rule['key'] as String).startsWith(
                            {
                                  'inventory': 'inv_',
                                  'cash': 'cash_',
                                  'profit': 'profit_',
                                  'best': 'best_',
                                }[id] ??
                                '__none__',
                          ),
                        )) ...[
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(9),
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              const Text('ترتيب حسب:'),
                              ...reportSortRules
                                  .where(
                                    (rule) =>
                                        (rule['key'] as String).startsWith(
                                          {
                                                'inventory': 'inv_',
                                                'cash': 'cash_',
                                                'profit': 'profit_',
                                                'best': 'best_',
                                              }[id] ??
                                              '__none__',
                                        ),
                                  )
                                  .toList()
                                  .asMap()
                                  .entries
                                  .map((entry) {
                                    final rule = entry.value;
                                    final key = rule['key'] as String;
                                    final label = key
                                        .replaceFirst(
                                          RegExp(
                                            r'^(inv_|cash_|profit_|best_)',
                                          ),
                                          '',
                                        )
                                        .replaceAll('_', ' ');
                                    return Chip(
                                      label: Text(
                                        '${entry.key + 1}. $label ${rule['ascending'] == true ? '↑' : '↓'}',
                                      ),
                                    );
                                  }),
                              TextButton.icon(
                                onPressed: () => refreshReport(() {
                                  reportSortRules.removeWhere(
                                    (rule) =>
                                        (rule['key'] as String).startsWith(
                                          {
                                                'inventory': 'inv_',
                                                'cash': 'cash_',
                                                'profit': 'profit_',
                                                'best': 'best_',
                                              }[id] ??
                                              '__none__',
                                        ),
                                  );
                                  reportSortKey = reportSortRules.isEmpty
                                      ? ''
                                      : reportSortRules.first['key'] as String;
                                  reportSortAscending = reportSortRules.isEmpty
                                      ? true
                                      : reportSortRules.first['ascending']
                                            as bool;
                                }),
                                icon: const Icon(Icons.clear),
                                label: const Text('مسح الترتيب'),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                    ],
                    if (id == 'inventory') ...[
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            'إجمالي قيمة المواد بالمستودع: ${money(currentStockValue)}',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 17,
                            ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                        child: TextField(
                          decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.search),
                            labelText: 'بحث عن مادة محددة',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          onChanged: (value) =>
                              refreshReport(() => inventorySearch = value),
                        ),
                      ),
                      if (inventoryRows.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('لا توجد مواد مطابقة للبحث.'),
                        )
                      else
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: ResponsiveDataTable(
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
                              final typeLabel = type;
                              return DataRow(
                                cells: [
                                  DataCell(Text('${entry.key + 1}')),
                                  DataCell(
                                    Text(name),
                                    onTap: () => _showStockItemMovementHistory(
                                      name,
                                      type,
                                    ),
                                  ),
                                  DataCell(Text(typeLabel)),
                                  DataCell(
                                    Text(
                                      '${quantity.toStringAsFixed(2)} ${item['unit'] ?? ''}',
                                    ),
                                  ),
                                  DataCell(Text(money(quantity * cost))),
                                  DataCell(
                                    Text(
                                      available ? 'متوفر' : 'نافذ',
                                      style: TextStyle(
                                        color: available
                                            ? Colors.green
                                            : Colors.red,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            }).toList(),
                          ),
                        ),
                    ] else if (id == 'purchaseItems') ...[
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'إجمالي مشتريات الفترة: ${money(purchasePeriodRows.fold<double>(0, (sum, row) => sum + n(row['total'])))}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                'إجمالي النتائج بعد التصفية: ${money(purchaseRows.fold<double>(0, (sum, row) => sum + n(row['total'])))}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 18,
                                  color: Colors.teal,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      TextField(
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.search),
                          labelText: 'بحث عن صنف أو مورد',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (v) =>
                            refreshReport(() => purchaseSearch = v),
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        initialValue: purchasePaymentFilter,
                        decoration: const InputDecoration(
                          labelText: 'طريقة الدفع',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: const ['الكل', 'نقدي', 'آجل']
                            .map(
                              (v) => DropdownMenuItem(value: v, child: Text(v)),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null)
                            refreshReport(() => purchasePaymentFilter = v);
                        },
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        initialValue: purchaseTypeFilter,
                        decoration: const InputDecoration(
                          labelText: 'تصفية حسب نوع المادة',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: ['الكل', ...types]
                            .map(
                              (v) => DropdownMenuItem(value: v, child: Text(v)),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null)
                            refreshReport(() => purchaseTypeFilter = v);
                        },
                      ),
                      const SizedBox(height: 8),
                      if (purchaseRows.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('لا توجد مشتريات مطابقة.'),
                        )
                      else
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: ResponsiveDataTable(
                            sortColumnIndex: reportSortKey.startsWith('buy_')
                                ? const [
                                    'buy_date',
                                    'buy_name',
                                    'buy_type',
                                    'buy_qty',
                                    'buy_total',
                                    'buy_payment',
                                  ].indexOf(reportSortKey)
                                : null,
                            sortAscending: reportSortAscending,
                            columns: [
                              DataColumn(
                                label: const Text('التاريخ'),
                                onSort: (_, __) => changeReportSort('buy_date'),
                              ),
                              DataColumn(
                                label: const Text('اسم الصنف'),
                                onSort: (_, __) => changeReportSort('buy_name'),
                              ),
                              DataColumn(
                                label: const Text('النوع'),
                                onSort: (_, __) => changeReportSort('buy_type'),
                              ),
                              DataColumn(
                                label: const Text('الكمية'),
                                onSort: (_, __) => changeReportSort('buy_qty'),
                              ),
                              DataColumn(
                                label: const Text('الإجمالي'),
                                onSort: (_, __) =>
                                    changeReportSort('buy_total'),
                              ),
                              DataColumn(
                                label: const Text('الدفع'),
                                onSort: (_, __) =>
                                    changeReportSort('buy_payment'),
                              ),
                            ],
                            rows: purchaseRows
                                .map(
                                  (row) => DataRow(
                                    cells: [
                                      DataCell(
                                        Text(
                                          rowDate(row)
                                                  ?.toIso8601String()
                                                  .substring(0, 10) ??
                                              '',
                                        ),
                                      ),
                                      DataCell(
                                        Text((row['name'] ?? '').toString()),
                                      ),
                                      DataCell(
                                        Text((row['type'] ?? '').toString()),
                                      ),
                                      DataCell(
                                        Text(
                                          n(row['quantity']).toStringAsFixed(2),
                                        ),
                                      ),
                                      DataCell(Text(money(n(row['total'])))),
                                      DataCell(
                                        Text(
                                          (row['payment'] ?? 'نقدي').toString(),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                    ] else if (id == 'expensesOnly') ...[
                      Card(
                        child: ListTile(
                          title: const Text('إجمالي المصاريف'),
                          trailing: Text(
                            money(
                              expenseRows.fold<double>(
                                0,
                                (sum, row) => sum + n(row['amount']),
                              ),
                            ),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                      TextField(
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.search),
                          labelText: 'بحث عن نوع مصروف أو بيان',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (v) =>
                            refreshReport(() => expenseSearch = v),
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        initialValue: expensePaymentFilter,
                        decoration: const InputDecoration(
                          labelText: 'طريقة الدفع',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: const ['الكل', 'نقدي', 'آجل', 'داخلي']
                            .map(
                              (v) => DropdownMenuItem(value: v, child: Text(v)),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null)
                            refreshReport(() => expensePaymentFilter = v);
                        },
                      ),
                      const SizedBox(height: 8),
                      if (expenseRows.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('لا توجد مصاريف مطابقة.'),
                        )
                      else
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: ResponsiveDataTable(
                            sortColumnIndex: reportSortKey.startsWith('exp_')
                                ? const [
                                    'exp_date',
                                    'exp_name',
                                    'exp_amount',
                                    'exp_payment',
                                  ].indexOf(reportSortKey)
                                : null,
                            sortAscending: reportSortAscending,
                            columns: [
                              DataColumn(
                                label: const Text('التاريخ'),
                                onSort: (_, __) => changeReportSort('exp_date'),
                              ),
                              DataColumn(
                                label: const Text('نوع المصروف'),
                                onSort: (_, __) => changeReportSort('exp_name'),
                              ),
                              DataColumn(
                                label: const Text('المبلغ'),
                                onSort: (_, __) =>
                                    changeReportSort('exp_amount'),
                              ),
                              DataColumn(
                                label: const Text('الدفع'),
                                onSort: (_, __) =>
                                    changeReportSort('exp_payment'),
                              ),
                              const DataColumn(label: Text('البيان')),
                            ],
                            rows: expenseRows
                                .map(
                                  (row) => DataRow(
                                    cells: [
                                      DataCell(
                                        Text(
                                          rowDate(row)
                                                  ?.toIso8601String()
                                                  .substring(0, 10) ??
                                              '',
                                        ),
                                      ),
                                      DataCell(
                                        Text(
                                          (row['name'] ?? 'مصروف').toString(),
                                        ),
                                      ),
                                      DataCell(Text(money(n(row['amount'])))),
                                      DataCell(
                                        Text(
                                          (row['payment'] ?? 'نقدي').toString(),
                                        ),
                                      ),
                                      DataCell(
                                        Text((row['note'] ?? '').toString()),
                                      ),
                                    ],
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                    ] else if (id == 'cash') ...[
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(cashOpeningLine),
                              Text(
                                'إجمالي المقبوضات: ${money(cashFilteredIncoming)}',
                              ),
                              Text(
                                'إجمالي المدفوعات: ${money(cashFilteredOutgoing)}',
                              ),
                              Text(cashClosingLine),
                            ],
                          ),
                        ),
                      ),
                      if (cashRows.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text(
                            'لا توجد حركات نقدية ضمن الفترة المحددة.',
                          ),
                        )
                      else ...[
                        const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 8,
                          ),
                          child: Text(
                            'تُعرض المقبوضات والمدفوعات على مستوى الفاتورة، اضغط على صف الفاتورة لعرض جميع موادها وتفاصيلها.',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.black54,
                            ),
                          ),
                        ),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: ResponsiveDataTable(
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
                              return DataRow(
                                onSelectChanged: (_) {
                                  final invoice = r['invoice'];
                                  final invoiceKey = r['invoiceKey'];
                                  if (invoice is Map<String, dynamic> &&
                                      invoiceKey is String) {
                                    showInvoiceDetails(invoiceKey, invoice);
                                  } else {
                                    _showCashMovementDetails(r);
                                  }
                                },
                                cells: [
                                  DataCell(Text(r['dateText'].toString())),
                                  DataCell(Text(r['type'].toString())),
                                  DataCell(Text(r['note'].toString())),
                                  DataCell(Text(r['party'].toString())),
                                  DataCell(
                                    Text(money(r['incoming'] as double)),
                                  ),
                                  DataCell(
                                    Text(money(r['outgoing'] as double)),
                                  ),
                                  DataCell(Text(money(r['balance'] as double))),
                                ],
                              );
                            }).toList(),
                          ),
                        ),
                      ],
                      ...lines
                          .where(
                            (line) =>
                                !line.contains(' — مقبوض: ') &&
                                !line.contains(' — مدفوع: ') &&
                                !line.startsWith('رصيد بداية الفترة:') &&
                                !line.startsWith('إجمالي المقبوضات') &&
                                !line.startsWith('إجمالي المدفوعات') &&
                                !line.startsWith('رصيد نهاية الفترة:'),
                          )
                          .map(
                            (line) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Text(
                                line,
                                textDirection: TextDirection.rtl,
                              ),
                            ),
                          ),
                    ] else if (id == 'profit') ...[
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'إجمالي الربح التقديري: ${money(filteredEstimatedProfit)}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 18,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'الفترة: ${start.toIso8601String().substring(0, 10)} إلى ${end.toIso8601String().substring(0, 10)}',
                              ),
                              const Text(
                                'تُحتسب تكلفة الصنف وفق آخر تكلفة شراء مسجلة، وتُسجل المصاريف التشغيلية بشكل مستقل.',
                                style: TextStyle(
                                  color: Colors.black54,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      heading(
                        'المواد المباعة والربح التقديري',
                        'الربح لكل مادة خلال الفترة المحددة',
                      ),
                      searchableDropdownField(
                        value: profitTypeFilter,
                        options: ['الكل', ...types],
                        decoration: const InputDecoration(
                          labelText: 'تصفية حسب نوع المادة',
                          border: OutlineInputBorder(),
                          prefixIcon: Icon(Icons.filter_list),
                        ),
                        onChanged: (value) => refreshReport(
                          () => profitTypeFilter = value ?? 'الكل',
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.search),
                          labelText: 'بحث عن مادة مباعة',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (value) =>
                            refreshReport(() => profitSearch = value),
                      ),
                      const SizedBox(height: 8),
                      if (profitRows
                          .where(
                            (entry) =>
                                '${entry.value['name']} ${entry.value['type']}'
                                    .toLowerCase()
                                    .contains(
                                      profitSearch.trim().toLowerCase(),
                                    ),
                          )
                          .isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text(
                            'لا توجد مواد مباعة مطابقة للبحث والتصفية خلال الفترة المحددة.',
                          ),
                        )
                      else
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: ResponsiveDataTable(
                            sortColumnIndex: reportSortKey.startsWith('profit_')
                                ? const [
                                    'profit_name',
                                    'profit_type',
                                    'profit_qty',
                                    'profit_sales',
                                    'profit_cost',
                                    'profit_estimated',
                                  ].indexOf(reportSortKey)
                                : null,
                            sortAscending: reportSortAscending,
                            columns: [
                              DataColumn(
                                label: const Text('اسم المادة'),
                                onSort: (_, __) =>
                                    changeReportSort('profit_name'),
                              ),
                              DataColumn(
                                label: const Text('نوع المادة'),
                                onSort: (_, __) =>
                                    changeReportSort('profit_type'),
                              ),
                              DataColumn(
                                label: const Text('الكمية المباعة'),
                                onSort: (_, __) =>
                                    changeReportSort('profit_qty'),
                              ),
                              DataColumn(
                                label: const Text('إجمالي المبيعات'),
                                onSort: (_, __) =>
                                    changeReportSort('profit_sales'),
                              ),
                              DataColumn(
                                label: const Text('تكلفة المواد'),
                                onSort: (_, __) =>
                                    changeReportSort('profit_cost'),
                              ),
                              DataColumn(
                                label: const Text('الربح التقديري'),
                                onSort: (_, __) =>
                                    changeReportSort('profit_estimated'),
                              ),
                            ],
                            rows: profitRows
                                .where(
                                  (entry) =>
                                      '${entry.value['name']} ${entry.value['type']}'
                                          .toLowerCase()
                                          .contains(
                                            profitSearch.trim().toLowerCase(),
                                          ),
                                )
                                .map(
                                  (entry) => DataRow(
                                    cells: [
                                      DataCell(
                                        Text(entry.value['name'].toString()),
                                      ),
                                      DataCell(
                                        Text(entry.value['type'].toString()),
                                      ),
                                      DataCell(
                                        Text(
                                          (entry.value['quantity'] as double)
                                              .toStringAsFixed(2),
                                        ),
                                      ),
                                      DataCell(
                                        Text(
                                          money(entry.value['sales'] as double),
                                        ),
                                      ),
                                      DataCell(
                                        Text(
                                          money(entry.value['cost'] as double),
                                        ),
                                      ),
                                      DataCell(
                                        Text(
                                          money(
                                            (entry.value['sales'] as double) -
                                                (entry.value['cost'] as double),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                    ] else if (id == 'best') ...[
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text('عدد الأصناف المباعة: ${bestRows.length}'),
                              Text(
                                'إجمالي الكميات المباعة: ${bestRows.fold<double>(0, (sum, row) => sum + row.value['quantity']!).toStringAsFixed(2)}',
                              ),
                              Text(
                                'إجمالي قيمة المبيعات: ${money(bestRows.fold<double>(0, (sum, row) => sum + row.value['sales']!))}',
                              ),
                            ],
                          ),
                        ),
                      ),
                      heading(
                        'ترتيب الأصناف حسب الكمية المباعة',
                        'من الأعلى مبيعاً إلى الأقل خلال الفترة المحددة',
                      ),
                      if (bestRows.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('لا توجد مبيعات خلال الفترة المحددة.'),
                        )
                      else
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: ResponsiveDataTable(
                            sortColumnIndex: reportSortKey.startsWith('best_')
                                ? const [
                                    '',
                                    'best_name',
                                    'best_qty',
                                    'best_sales',
                                  ].indexOf(reportSortKey)
                                : null,
                            sortAscending: reportSortAscending,
                            columns: [
                              const DataColumn(label: Text('الترتيب')),
                              DataColumn(
                                label: const Text('الصنف'),
                                onSort: (_, __) =>
                                    changeReportSort('best_name'),
                              ),
                              DataColumn(
                                label: const Text('إجمالي الكمية المباعة'),
                                onSort: (_, __) => changeReportSort('best_qty'),
                              ),
                              DataColumn(
                                label: const Text('إجمالي المبيعات'),
                                onSort: (_, __) =>
                                    changeReportSort('best_sales'),
                              ),
                            ],
                            rows: bestRows
                                .asMap()
                                .entries
                                .map(
                                  (entry) => DataRow(
                                    cells: [
                                      DataCell(Text('${entry.key + 1}')),
                                      DataCell(Text(entry.value.key)),
                                      DataCell(
                                        Text(
                                          entry.value.value['quantity']!
                                              .toStringAsFixed(2),
                                        ),
                                      ),
                                      DataCell(
                                        Text(
                                          money(entry.value.value['sales']!),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                    ] else ...[
                      ...lines.map(
                        (line) => Card(
                          margin: const EdgeInsets.symmetric(vertical: 3),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            child: Text(line, textDirection: TextDirection.rtl),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget stockQuantityAuditSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heading(
          'كميات المخزون الحالية',
          'يمكن تغيير وحدة العرض؛ الحساب الفعلي يبقى بالوحدة الأساسية',
        ),
        ...stockItems.map((item) {
          final name = item['name'].toString();
          final type = normalizeType(item['type']);
          final baseUnit = item['unit']?.toString() ?? defaultUnit;
          final definition = findItem(name, type);
          final options = itemUnits(definition);
          if (options.isEmpty) options.add({'name': baseUnit, 'factor': 1.0});
          final key = '$name|$type';
          final selectedUnit =
              options.any(
                (entry) => entry['name'] == inventoryDisplayUnits[key],
              )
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
              subtitle: Text(
                '$type • الأساس: $baseUnit • الحد الأدنى: ${minimum.toStringAsFixed(2)} $baseUnit • $status',
              ),
              trailing: SizedBox(
                width: 145,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Expanded(
                      child: Text(
                        quantity.toStringAsFixed(2),
                        textAlign: TextAlign.end,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: searchableDropdownField(
                        value: selectedUnit,
                        options: options
                            .map((entry) => entry['name'].toString())
                            .toList(),
                        decoration: const InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.zero,
                        ),
                        onChanged: (value) {
                          if (value != null)
                            setState(() => inventoryDisplayUnits[key] = value);
                        },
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

        purchasesExpensesBreakdown(
          'المشتريات والمصاريف – اليوم',
          todayDate,
          todayDate,
        ),
        purchasesExpensesBreakdown(
          'المشتريات والمصاريف – الأسبوع',
          weekStart,
          todayDate,
        ),
        purchasesExpensesBreakdown(
          'المشتريات والمصاريف – الشهر',
          monthStart,
          monthEnd,
        ),
        profitLossBreakdown(todayDate, todayDate, 'اليوم'),
        profitLossBreakdown(weekStart, todayDate, 'الأسبوع'),
        profitLossBreakdown(monthStart, monthEnd, 'الشهر'),

        heading('قيمة المخزون الحالي', 'تقدير حسب آخر سعر شراء'),
        ...types.map((type) {
          double value = 0;
          for (final item in stockItems.where((e) => e['type'] == type)) {
            value +=
                stock(item['name'].toString(), type) *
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

        if (customRangeSelected &&
            customStart != null &&
            customEnd != null) ...[
          salesBreakdown(
            'تفصيل المبيعات للفترة المخصصة',
            customStart!,
            customEnd!,
          ),
          purchasesExpensesBreakdown(
            'المشتريات والمصاريف – الفترة المخصصة',
            customStart!,
            customEnd!,
          ),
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
    final reports = <(String, String, IconData)>[
      ('sales', 'تقرير المبيعات', Icons.point_of_sale),
      ('purchases', 'تقرير المشتريات والمصاريف', Icons.receipt_long),
      ('capital', 'تقرير رأس المال', Icons.account_balance),
      ('cash', 'تقرير حركة الصندوق', Icons.wallet),
      ('profit', 'تقرير الأرباح والخسائر', Icons.trending_up),
      ('best', 'الأصناف الأكثر مبيعاً', Icons.star),
    ];
    return ListView(
      padding: const EdgeInsets.only(bottom: 20),
      children: [
        heading(
          'التقارير',
          'اختر التقرير والفترة ثم اعرضه أو اطبعه أو احفظه PDF',
        ),
        ...reports.map(
          (r) => Card(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            child: ListTile(
              leading: CircleAvatar(child: Icon(r.$3)),
              title: Text(
                r.$2,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const Text('عرض التفاصيل • طباعة • حفظ PDF'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => openReport(r.$1, r.$2),
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.all(14),
          child: Text(
            'ملاحظة: قيمة المخزون والربح تقديريان وفق تكلفة الوحدة المتاحة حالياً. لا تدخل المعدات والأصول الثابتة في رأس المال.',
            style: TextStyle(color: Colors.grey),
          ),
        ),
      ],
    );
  }

  DateTime? customStart;
  DateTime? customEnd;
  bool customRangeSelected = false;

  // ---------------- النسخ الاحتياطي ----------------

  Future<void> _createAccountRecoveryCode() async {
    if (authenticatedRole.value != 'manager') { msg('إعداد رمز الاسترداد متاح للمدير فقط.'); return; }
    final account = await _currentLoginAccount(), username = authenticatedUsername.value.trim().toLowerCase();
    if (account.isEmpty || account['role']?.toString() != 'manager') { msg('تعذر تحديد حساب المدير الحالي.'); return; }
    final code = _newAccountRecoveryCode(), salt = _newPasswordSalt(); account['recoveryCodeSalt'] = salt; account['recoveryCodeHash'] = _recoveryCodeDigest(code, salt);
    final prefs = await SharedPreferences.getInstance();
    final rows = (prefs.getStringList(_accountsStorageKey) ?? <String>[]).map((raw) { try { return Map<String, dynamic>.from(jsonDecode(raw) as Map); } catch (_) { return <String, dynamic>{}; } }).where((a) => a.isNotEmpty).toList();
    final index = rows.indexWhere((a) => a['role']?.toString() == 'manager' && a['username']?.toString().trim().toLowerCase() == username);
    if (index < 0) { msg('لم يتم العثور على حساب المدير.'); return; }
    rows[index] = account; await prefs.setStringList(_accountsStorageKey, rows.map(jsonEncode).toList());
    if (!mounted) return;
    await showDialog<void>(context: context, barrierDismissible: false, builder: (ctx) => AlertDialog(title: const Text('رمز استرداد الحساب'), content: Column(mainAxisSize: MainAxisSize.min, children: [const Text('هذا رمز جديد وسيُبطل الرمز السابق. احتفظ به خارج الهاتف؛ لن نتمكن من عرضه مرة أخرى.'), SelectableText(code, textDirection: TextDirection.ltr, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)), OutlinedButton.icon(onPressed: () => Clipboard.setData(ClipboardData(text: code)), icon: const Icon(Icons.copy), label: const Text('نسخ الرمز'))]), actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('احتفظت بالرمز'))]));
  }

  Widget backupPage() {
    return ListView(
      children: [
        heading('النسخ الاحتياطي', 'حفظ بيانات التطبيق واستعادتها'),
        Card(child: ListTile(leading: const Icon(Icons.key), title: const Text('إنشاء / تجديد رمز استرداد الحساب'), subtitle: const Text('رمز مستقل لاستعادة كلمة المرور أو الحساب على هاتف جديد'), onTap: _createAccountRecoveryCode)),
        Card(
          child: ListTile(
            leading: const Icon(Icons.file_upload_outlined),
            title: const Text('تصدير نسخة احتياطية'),
            subtitle: const Text(
              'نسخة شاملة للسجلات والإعدادات وحسابات المستخدمين مع التحقق من سلامة الملف',
            ),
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
            'تتضمن النسخة السجلات والإعدادات وحسابات المستخدمين. لا تتضمن ترخيص الجهاز أو تاريخ التجربة؛ فهما مرتبطان بالجهاز. احتفظ بنسخة خارج الهاتف بشكل دوري.',
            style: TextStyle(color: Colors.grey),
          ),
        ),
      ],
    );
  }

  Future<void> editUnitsSetting() async {
    if (!hasPagePermission(16)) {
      msg('ليس لديك صلاحية لتنفيذ هذه العملية');
      return;
    }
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
    if (!hasPagePermission(16)) {
      msg('ليس لديك صلاحية لتنفيذ هذه العملية');
      return;
    }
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
    if (parsed.isEmpty) parsed.add('عام');

    setState(() => settings['types'] = parsed);
    await saveData();
    msg('تم حفظ تصنيفات الأصناف المخصصة.');
  }

  Future<void> editInvoicePrintSettings() async {
    if (!hasPagePermission(16)) {
      msg('ليس لديك صلاحية لتنفيذ هذه العملية');
      return;
    }
    final fonts = settings['invoiceFontSizes'] is Map
        ? Map<String, dynamic>.from(settings['invoiceFontSizes'] as Map)
        : <String, dynamic>{};
    final header = settings['invoicePrintHeader'] is Map
        ? Map<String, dynamic>.from(settings['invoicePrintHeader'] as Map)
        : <String, dynamic>{};
    final footer = settings['invoicePrintEnding'] is Map
        ? Map<String, dynamic>.from(settings['invoicePrintEnding'] as Map)
        : <String, dynamic>{};
    final body = settings['invoicePrintBody'] is Map
        ? Map<String, dynamic>.from(settings['invoicePrintBody'] as Map)
        : <String, dynamic>{};
    final headerController = TextEditingController(
      text: (header['content'] ??
          '{اسم النشاط التجاري}\\nالعنوان: {العنوان}\\nالهاتف: {الهاتف}\\nالسجل التجاري: {السجل التجاري}\\nالرقم الضريبي: {الرقم الضريبي}\\n{بيانات أخرى}').toString(),
    );
    final footerController = TextEditingController(
      text: (footer['content'] ?? 'شكراً لثقتكم بـ{اسم النشاط التجاري}').toString(),
    );
// Keep every invoice font setting inside the shared 6–36 pt range.
    double invoiceFontValue(num? value, double fallback) =>
        (value?.toDouble() ?? fallback).clamp(6.0, 36.0).toDouble();
    final fontValues = <String, double>{
      'storeTitle': invoiceFontValue(fonts['storeTitle'] as num?, 15),
      'header': invoiceFontValue(fonts['header'] as num?, 8.5),
      'details': invoiceFontValue(fonts['details'] as num?, 8.5),
      'table': invoiceFontValue(fonts['table'] as num?, 7.5),
      'totals': invoiceFontValue(fonts['totals'] as num?, 8.5),
      'footer': invoiceFontValue(
        fonts['footer'] as num? ?? footer['fontSize'] as num?,
        10.0,
      ),
    };
    var headerAlignment = (header['alignment'] ?? 'وسط').toString();
    var footerAlignment = (footer['alignment'] ?? 'وسط').toString();
    var headerColor = (header['color'] ?? '#666666').toString();
    var headerBold = header['bold'] == true;
    var headerLineSpacing = (header['lineSpacing'] as num?)?.toDouble() ?? 2.0;
    var bodyColor = (body['color'] ?? '#222222').toString();
    var bodyBold = body['bold'] == true;
    var bodyRowSpacing =
        ((body['rowSpacing'] as num?)?.toDouble() ?? 2.0).clamp(0.0, 10.0).toDouble();
    var totalsSpacing = ((body['totalsSpacing'] as num?)?.toDouble() ?? 2.0).clamp(0.0, 12.0).toDouble();
    var footerColor = (footer['color'] ?? '#222222').toString();
    const colors = <String, String>{
      'أسود': '#222222', 'رمادي': '#666666', 'أزرق': '#174EA6',
      'أخضر': '#26734D', 'أحمر': '#A83232', 'ذهبي': '#A17A32',
    };
    Widget colorPicker(String title, String value, ValueChanged<String> changed) =>
        DropdownButtonFormField<String>(
          initialValue: colors.values.contains(value) ? value : '#222222',
          decoration: InputDecoration(labelText: title, border: const OutlineInputBorder(), isDense: true),
          items: colors.entries.map((e) => DropdownMenuItem(
            value: e.value,
            child: Row(children: [
              Container(width: 18, height: 18, decoration: BoxDecoration(color: Color(int.parse('FF${e.value.substring(1)}', radix: 16)), shape: BoxShape.circle)),
              const SizedBox(width: 8), Text(e.key),
            ]),
          )).toList(),
          onChanged: (v) { if (v != null) changed(v); },
        );
    Widget alignmentPicker(String title, String value, ValueChanged<String> changed) =>
        DropdownButtonFormField<String>(
          initialValue: ['يمين', 'وسط', 'يسار'].contains(value) ? value : 'وسط',
          decoration: InputDecoration(labelText: title, border: const OutlineInputBorder(), isDense: true),
          items: const ['يمين', 'وسط', 'يسار'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
          onChanged: (v) { if (v != null) changed(v); },
        );

    String previewInvoiceText(String value) => value
        .replaceAll('{اسم النشاط التجاري}', (settings['storeName'] ?? 'اسم النشاط التجاري').toString())
        .replaceAll('{العنوان}', (settings['storeAddress'] ?? '').toString())
        .replaceAll('{الهاتف}', (settings['storePhone'] ?? '').toString())
        .replaceAll('{السجل التجاري}', (settings['storeCommercialRegister'] ?? '').toString())
        .replaceAll('{الرقم الضريبي}', (settings['storeTaxNumber'] ?? '').toString())
        .replaceAll('{بيانات أخرى}', (settings['storeOtherDetails'] ?? '').toString());
    Color previewColor(String hex) {
      try { return Color(int.parse('FF${hex.replaceAll('#', '')}', radix: 16)); }
      catch (_) { return Colors.black; }
    }
    TextAlign previewAlignment(String value) => value == 'يمين'
        ? TextAlign.right : value == 'يسار' ? TextAlign.left : TextAlign.center;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, refresh) => AlertDialog(
          title: const Text('إعدادات طباعة الفواتير'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('رأس الفاتورة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  const SizedBox(height: 8),
                  TextField(
                    controller: headerController, onChanged: (_) => refresh(() {}), minLines: 2, maxLines: 6,
                    decoration: const InputDecoration(
                      labelText: 'محتوى رأس الفاتورة',
                      helperText: 'المتغيرات: {اسم النشاط التجاري}، {العنوان}، {الهاتف}، {السجل التجاري}، {الرقم الضريبي}، {بيانات أخرى}',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  alignmentPicker('محاذاة رأس الفاتورة', headerAlignment, (v) => refresh(() => headerAlignment = v)),
                  const SizedBox(height: 8),
                  colorPicker('لون خط رأس الفاتورة', headerColor, (v) => refresh(() => headerColor = v)),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('خط غامق لرأس الفاتورة'),
                    value: headerBold,
                    onChanged: (v) => refresh(() => headerBold = v),
                  ),
                  Row(
                    children: [
                      const Text('تباعد أسطر رأس الفاتورة'),
                      const Spacer(),
                      Text(headerLineSpacing.toStringAsFixed(1)),
                    ],
                  ),
                  Slider(
                    value: headerLineSpacing.clamp(0.0, 10.0).toDouble(),
                    min: 0,
                    max: 10,
                    divisions: 20,
                    label: headerLineSpacing.toStringAsFixed(1),
                    onChanged: (v) => refresh(() => headerLineSpacing = v),
                  ),
                  const Divider(height: 28),
                  const Text('تذييل الفاتورة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  const SizedBox(height: 8),
                  TextField(controller: footerController, onChanged: (_) => refresh(() {}), minLines: 1, maxLines: 4,
                    decoration: const InputDecoration(labelText: 'محتوى التذييل', border: OutlineInputBorder())),
                  const SizedBox(height: 8),
                  alignmentPicker('محاذاة التذييل', footerAlignment, (v) => refresh(() => footerAlignment = v)),
                  const SizedBox(height: 8),
                  colorPicker('لون خط التذييل', footerColor, (v) => refresh(() => footerColor = v)),
                  const Divider(height: 28),
                  const Text('محتوى الفاتورة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  const SizedBox(height: 8),
                  colorPicker('لون خط المحتوى', bodyColor, (v) => refresh(() => bodyColor = v)),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('خط غامق لمحتوى الفاتورة'),
                    value: bodyBold,
                    onChanged: (v) => refresh(() => bodyBold = v),
                  ),
                  Row(
                    children: [
                      const Text('تباعد أسطر محتوى الفاتورة'),
                      const Spacer(),
                      Text(bodyRowSpacing.toStringAsFixed(1)),
                    ],
                  ),
                  Slider(
                    value: bodyRowSpacing,
                    min: 0,
                    max: 10,
                    divisions: 20,
                    label: bodyRowSpacing.toStringAsFixed(1),
                    onChanged: (v) => refresh(() => bodyRowSpacing = v),
                  ),
                  const Divider(height: 20),
                  Row(children: [const Text('تباعد الإجماليات'), const Spacer(), Text(totalsSpacing.toStringAsFixed(1))]),
                  Slider(value: totalsSpacing, min: 0, max: 12, divisions: 24, label: totalsSpacing.toStringAsFixed(1), onChanged: (v) => refresh(() => totalsSpacing = v)),
                  const Text('أحجام الخطوط (مرجع A4)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  ...[
                    ('storeTitle', 'اسم المتجر'),
                    ('header', 'بيانات المتجر'),
                    ('details', 'معلومات الفاتورة'),
                    ('table', 'جدول الأصناف'),
                    ('totals', 'الإجماليات'),
                    ('footer', 'تذييل الفاتورة'),
                  ].map((entry) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(children: [Text(entry.$2), const Spacer(), Text(fontValues[entry.$1]!.toStringAsFixed(1))]),
                      Slider(
                        value: fontValues[entry.$1]!.clamp(6.0, 36.0).toDouble(),
                        min: 6,
                        max: 36,
                        divisions: 60,
                        label: fontValues[entry.$1]!.toStringAsFixed(1),
                        onChanged: (v) => refresh(() => fontValues[entry.$1] = v),
                      ),
                    ],
                  )),
                  const Divider(height: 28),
                  const Text('معاينة الفاتورة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  const SizedBox(height: 8),
                  Card(
                    color: Colors.white,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: previewInvoiceText(headerController.text)
                                .split('\n')
                                .where((line) => line.trim().isNotEmpty)
                                .toList()
                                .asMap()
                                .entries
                                .map((entry) => Padding(
                                      padding: EdgeInsets.only(
                                        bottom: entry.key == previewInvoiceText(headerController.text).split('\n').where((line) => line.trim().isNotEmpty).length - 1
                                            ? 0
                                            : headerLineSpacing,
                                      ),
                                      child: Text(
                                        entry.value,
                                        textAlign: previewAlignment(headerAlignment),
                                        style: TextStyle(
                                          color: previewColor(headerColor),
                                          fontSize: entry.key == 0
                                              ? fontValues['storeTitle']!
                                              : fontValues['header']!,
                                          fontWeight: headerBold ? FontWeight.bold : FontWeight.normal,
                                        ),
                                      ),
                                    ))
                                .toList(),
                          ),
                          const Divider(color: Colors.black45),
                          Text('رقم الفاتورة: ١٢٣٤', textAlign: TextAlign.right,
                            style: TextStyle(color: previewColor(bodyColor), fontSize: fontValues['details'], fontWeight: bodyBold ? FontWeight.bold : FontWeight.normal)),
                          Text('التاريخ: 2026-12-19     الوقت: 10:30', textAlign: TextAlign.right,
                            style: TextStyle(color: previewColor(bodyColor), fontSize: fontValues['details'], fontWeight: bodyBold ? FontWeight.bold : FontWeight.normal)),
                          const SizedBox(height: 8),
                          Table(
                            border: TableBorder.all(color: Colors.black26),
                            children: [
                              ['م', 'الصنف', 'الكمية', 'الإجمالي'],
                              ['1', 'مثال صنف', '2', '20.00'],
                            ].map((row) => TableRow(children: row.map((cell) => Padding(
                              padding: EdgeInsets.symmetric(horizontal: 5, vertical: bodyRowSpacing),
                              child: Text(cell, textAlign: TextAlign.center,
                                style: TextStyle(color: previewColor(bodyColor), fontWeight: bodyBold ? FontWeight.bold : FontWeight.normal, fontSize: fontValues['table'])),
                            )).toList())).toList(),
                          ),
                          const SizedBox(height: 8),
                          Row(textDirection: TextDirection.rtl, children: [
                             Expanded(child: Text('إجمالي الفاتورة: 20.00', style: TextStyle(color: previewColor(bodyColor), fontSize: fontValues['totals'], fontWeight: FontWeight.bold))),
                             const SizedBox(width: 6),
                             Expanded(child: Text('الحسم: 0.00', style: TextStyle(color: previewColor(bodyColor), fontSize: fontValues['totals']))),
                           ]),
                           SizedBox(height: totalsSpacing),
                           Row(textDirection: TextDirection.rtl, children: [
                             Expanded(child: Text('الإجمالي بعد الحسم: 20.00', style: TextStyle(color: previewColor(bodyColor), fontSize: fontValues['totals'], fontWeight: FontWeight.bold))),
                             const SizedBox(width: 6),
                             Expanded(child: Text('رصيد سابق: 0.00', style: TextStyle(color: previewColor(bodyColor), fontSize: fontValues['totals']))),
                           ]),
                           SizedBox(height: totalsSpacing),
                           Row(textDirection: TextDirection.rtl, children: [
                             Expanded(child: Text('دفعة: 20.00', style: TextStyle(color: previewColor(bodyColor), fontSize: fontValues['totals']))),
                             const SizedBox(width: 6),
                             Expanded(child: Text('باقي: 0.00', style: TextStyle(color: previewColor(bodyColor), fontSize: fontValues['totals'], fontWeight: FontWeight.bold))),
                           ]),
                           Text(
                             previewInvoiceText(footerController.text),
                            textAlign: previewAlignment(footerAlignment),
                            style: TextStyle(color: previewColor(footerColor), fontSize: fontValues['footer']),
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
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton.icon(
              icon: const Icon(Icons.save),
              label: const Text('حفظ إعدادات الفواتير'),
              onPressed: () async {
                settings['invoicePrintHeader'] = {'content': headerController.text, 'alignment': headerAlignment, 'color': headerColor, 'bold': headerBold, 'lineSpacing': headerLineSpacing};
                settings['invoicePrintEnding'] = {'content': footerController.text, 'fontSize': fontValues['footer'], 'alignment': footerAlignment, 'color': footerColor};
                settings['invoiceFontSizes'] = {...fontValues};
                settings['invoicePrintBody'] = {
                  'color': bodyColor,
                  'bold': bodyBold,
                  'rowSpacing': bodyRowSpacing,
                  'totalsSpacing': totalsSpacing,
                };
                await saveData();
                if (dialogContext.mounted) Navigator.pop(dialogContext);
                if (mounted) setState(() {});
                msg('تم حفظ إعدادات طباعة الفواتير');
              },
            ),
          ],
        ),
      ),
    );
    headerController.dispose();
    footerController.dispose();
  }

  Future<void> editStoreDetails() async {
    if (!hasPagePermission(16)) {
      msg('ليس لديك صلاحية لتنفيذ هذه العملية');
      return;
    }
    final value = await form(
      title: 'تعديل بيانات النشاط التجاري',
      fields: [
        FormInput(
          'storeName',
          'اسم النشاط التجاري',
          initial: (settings['storeName'] ?? 'اسم النشاط التجاري').toString(),
        ),
        FormInput(
          'storePhone',
          'رقم الهاتف',
          initial: (settings['storePhone'] ?? '').toString(),
          required: false,
        ),
        FormInput(
          'storeAddress',
          'عنوان النشاط التجاري',
          initial: (settings['storeAddress'] ?? '').toString(),
          required: false,
        ),
        FormInput(
          'storeCommercialRegister',
          'السجل التجاري',
          initial: (settings['storeCommercialRegister'] ?? '').toString(),
          required: false,
        ),
        FormInput(
          'storeTaxNumber',
          'الرقم الضريبي',
          initial: (settings['storeTaxNumber'] ?? '').toString(),
          required: false,
        ),
        FormInput(
          'storeOtherDetails',
          'بيانات أخرى',
          initial: (settings['storeOtherDetails'] ?? '').toString(),
          required: false,
        ),
      ],
    );
    if (value == null) return;
    settings['storeName'] = value['storeName']!.trim().isEmpty
        ? 'اسم النشاط التجاري'
        : value['storeName']!.trim();
    settings['storePhone'] = value['storePhone']!.trim();
    settings['storeAddress'] = value['storeAddress']!.trim();
    settings['storeCommercialRegister'] = value['storeCommercialRegister']!
        .trim();
    settings['storeTaxNumber'] = value['storeTaxNumber']!.trim();
    settings['storeOtherDetails'] = value['storeOtherDetails']!.trim();
    await saveData();
    if (mounted) setState(() {});
    msg('تم حفظ بيانات النشاط التجاري');
  }

  Future<void> editReportPrintSettings() async {
    if (!hasPagePermission(16)) {
      msg('ليس لديك صلاحية لتنفيذ هذه العملية');
      return;
    }
    const colors = <String, String>{
      'أسود': '#222222',
      'رمادي': '#666666',
      'أزرق': '#174EA6',
      'أخضر': '#26734D',
      'أحمر': '#A83232',
      'ذهبي': '#A17A32',
    };
    Map<String, dynamic> currentConfig(
      String key,
      Map<String, dynamic> fallback,
    ) {
      final value = settings[key];
      return value is Map
          ? {...fallback, ...Map<String, dynamic>.from(value)}
          : fallback;
    }

    final header = currentConfig('reportPrintHeader', {
      'content': '{اسم النشاط التجاري}\nالعنوان: {العنوان}\nالهاتف: {الهاتف}',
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
    final headerController = TextEditingController(
      text: header['content'].toString(),
    );
    final footerController = TextEditingController(
      text: footer['content'].toString(),
    );
    var headerSize = (header['fontSize'] as num).toDouble();
    var footerSize = (footer['fontSize'] as num).toDouble();
    var headerSpacing = (header['lineSpacing'] as num).toDouble();
    var footerSpacing = (footer['lineSpacing'] as num).toDouble();
    var headerAlignment = header['alignment'].toString();
    var footerAlignment = footer['alignment'].toString();
    var headerColor = colors.values.contains(header['color'])
        ? header['color'].toString()
        : '#666666';
    var footerColor = colors.values.contains(footer['color'])
        ? footer['color'].toString()
        : '#666666';

    String previewText(String value) => value
        .replaceAll(
          '{اسم النشاط التجاري}',
          (settings['storeName'] ?? 'اسم النشاط التجاري').toString(),
        )
        .replaceAll('{الهاتف}', (settings['storePhone'] ?? '').toString())
        .replaceAll('{العنوان}', (settings['storeAddress'] ?? '').toString())
        .replaceAll('{عنوان التقرير}', 'تقرير المبيعات')
        .replaceAll('{الفترة}', '2026-12-01 إلى 2026-12-11')
        .replaceAll(
          '{تاريخ الطباعة}',
          DateTime.now()
              .toIso8601String()
              .substring(0, 16)
              .replaceFirst('T', ' '),
        )
        .replaceAll('{صفحة}', '1')
        .replaceAll('{عدد الصفحات}', '3');

    Widget colorDropdown(String value, ValueChanged<String?> onChanged) =>
        DropdownButtonFormField<String>(
          initialValue: value,
          decoration: const InputDecoration(
            labelText: 'لون النص',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          items: colors.entries
              .map(
                (entry) => DropdownMenuItem(
                  value: entry.value,
                  child: Row(
                    children: [
                      Container(
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          color: Color(
                            int.parse(
                              'FF${entry.value.substring(1)}',
                              radix: 16,
                            ),
                          ),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(entry.key),
                    ],
                  ),
                ),
              )
              .toList(),
          onChanged: onChanged,
        );

    Widget alignmentDropdown(String value, ValueChanged<String?> onChanged) =>
        DropdownButtonFormField<String>(
          initialValue: value,
          decoration: const InputDecoration(
            labelText: 'المحاذاة',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          items: const ['يمين', 'وسط', 'يسار']
              .map((item) => DropdownMenuItem(value: item, child: Text(item)))
              .toList(),
          onChanged: onChanged,
        );

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, refresh) => AlertDialog(
          title: const Text('إعدادات طباعة التقارير'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'رأس التقرير',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: headerController,
                    onChanged: (_) => refresh(() {}),
                    minLines: 2,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      labelText: 'محتوى الرأس',
                      helperText:
                          'يمكنك استخدام: {اسم النشاط التجاري}، {الهاتف}، {العنوان}، {عنوان التقرير}، {الفترة}، {تاريخ الطباعة}',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Text('حجم الخط'),
                      const Spacer(),
                      Text('${headerSize.toStringAsFixed(0)}'),
                    ],
                  ),
                  Slider(
                    value: headerSize.clamp(8.0, 24.0).toDouble(),
                    min: 8,
                    max: 24,
                    divisions: 16,
                    onChanged: (v) => refresh(() => headerSize = v),
                  ),
                  Row(
                    children: [
                      const Text('تباعد الأسطر'),
                      const Spacer(),
                      Text('${headerSpacing.toStringAsFixed(0)}'),
                    ],
                  ),
                  Slider(
                    value: headerSpacing.clamp(0.0, 12.0).toDouble(),
                    min: 0,
                    max: 12,
                    divisions: 12,
                    onChanged: (v) => refresh(() => headerSpacing = v),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: alignmentDropdown(headerAlignment, (v) {
                          if (v != null) refresh(() => headerAlignment = v);
                        }),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: colorDropdown(headerColor, (v) {
                          if (v != null) refresh(() => headerColor = v);
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Card(
                    color: Theme.of(context).colorScheme.surface,
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Align(
                        alignment: headerAlignment == 'يمين'
                            ? Alignment.centerRight
                            : headerAlignment == 'يسار'
                            ? Alignment.centerLeft
                            : Alignment.center,
                        child: Text(
                          previewText(headerController.text),
                          textAlign: headerAlignment == 'يمين'
                              ? TextAlign.right
                              : headerAlignment == 'يسار'
                              ? TextAlign.left
                              : TextAlign.center,
                          style: TextStyle(
                            fontSize: headerSize,
                            height: 1 + headerSpacing / 14,
                            color: Color(
                              int.parse(
                                'FF${headerColor.substring(1)}',
                                radix: 16,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const Divider(height: 28),
                  const Text(
                    'تذييل التقرير',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: footerController,
                    onChanged: (_) => refresh(() {}),
                    minLines: 1,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      labelText: 'محتوى التذييل',
                      helperText:
                          'يمكنك استخدام: {اسم النشاط التجاري}، {عنوان التقرير}، {تاريخ الطباعة}، {صفحة}، {عدد الصفحات}',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Text('حجم الخط'),
                      const Spacer(),
                      Text('${footerSize.toStringAsFixed(0)}'),
                    ],
                  ),
                  Slider(
                    value: footerSize.clamp(8.0, 24.0).toDouble(),
                    min: 8,
                    max: 24,
                    divisions: 16,
                    onChanged: (v) => refresh(() => footerSize = v),
                  ),
                  Row(
                    children: [
                      const Text('تباعد الأسطر'),
                      const Spacer(),
                      Text('${footerSpacing.toStringAsFixed(0)}'),
                    ],
                  ),
                  Slider(
                    value: footerSpacing.clamp(0.0, 12.0).toDouble(),
                    min: 0,
                    max: 12,
                    divisions: 12,
                    onChanged: (v) => refresh(() => footerSpacing = v),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: alignmentDropdown(footerAlignment, (v) {
                          if (v != null) refresh(() => footerAlignment = v);
                        }),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: colorDropdown(footerColor, (v) {
                          if (v != null) refresh(() => footerColor = v);
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Card(
                    color: Theme.of(context).colorScheme.surface,
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Align(
                        alignment: footerAlignment == 'يمين'
                            ? Alignment.centerRight
                            : footerAlignment == 'يسار'
                            ? Alignment.centerLeft
                            : Alignment.center,
                        child: Text(
                          previewText(footerController.text),
                          textAlign: footerAlignment == 'يمين'
                              ? TextAlign.right
                              : footerAlignment == 'يسار'
                              ? TextAlign.left
                              : TextAlign.center,
                          style: TextStyle(
                            fontSize: footerSize,
                            height: 1 + footerSpacing / 14,
                            color: Color(
                              int.parse(
                                'FF${footerColor.substring(1)}',
                                radix: 16,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.save),
              label: const Text('حفظ إعدادات التقارير'),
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
                await saveData();
                if (dialogContext.mounted) Navigator.pop(dialogContext);
                if (mounted) setState(() {});
                msg('تم حفظ إعدادات طباعة التقارير');
              },
            ),
          ],
        ),
      ),
    );
    headerController.dispose();
    footerController.dispose();
  }

  Future<void> editGeneralSettings() async {
    if (!hasPagePermission(16)) {
      msg('ليس لديك صلاحية لتنفيذ هذه العملية');
      return;
    }
    final value = await form(
      title: 'الإعدادات العامة',
      fields: [
        FormInput(
          'currencySymbol',
          'رمز العملة',
          initial: settings['currencySymbol']?.toString() ?? '',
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
        FormInput(
          'types',
          'تصنيفات الأصناف (افصل بين التصنيفات بفاصلة)',
          initial: types.join('، '),
        ),
      ],
    );
    if (value == null) return;

    final digits = int.tryParse(value['decimalDigits'] ?? '') ?? 2;
    final parsedTypes = (value['types'] ?? '')
        .split(RegExp(r'[,،]'))
        .map((type) => type.trim())
        .where((type) => type.isNotEmpty)
        .toSet()
        .toList();
    if (!parsedTypes.contains('عام')) parsedTypes.insert(0, 'عام');

    // احتفظ بالتصنيفات المرتبطة بأصناف أو حركات سابقة حتى لا تتأثر السجلات.
    for (final section in [
      'items',
      'purchases',
      'sales',
      'stockIssues',
      'stockAdjustments',
    ]) {
      for (final row in data[section] ?? <Map<String, dynamic>>[]) {
        final existingType = normalizeType(row['type']);
        if (existingType.isNotEmpty && !parsedTypes.contains(existingType)) {
          parsedTypes.add(existingType);
        }
      }
    }

    setState(() {
      settings['currencySymbol'] = (value['currencySymbol'] ?? '').trim();
      settings['decimalDigits'] = digits.clamp(0, 4).toInt();
      settings['defaultUnit'] = value['defaultUnit'] ?? units.first;
      settings['types'] = parsedTypes;
    });
    await saveData();
    msg('تم حفظ الإعدادات العامة');
  }

  Future<void> clearAllData() async {
    if (authenticatedRole.value != 'manager') {
      msg('تصفير البيانات متاح للمدير فقط');
      return;
    }
    if (!_cashPasswordIsConfigured()) {
      msg('يجب تعيين كلمة مرور الصندوق من الإعدادات أولاً قبل تصفير البيانات');
      return;
    }
    final entered = await _promptCashPassword(
      'أدخل كلمة المرور لتصفير كافة البيانات',
    );
    if (entered == null) return;
    if (!_cashPasswordMatches(entered)) {
      msg('كلمة المرور غير صحيحة، لم يتم حذف أي بيانات');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('تحذير: حذف كافة البيانات'),
        content: const Text(
          'سيتم حذف جميع السجلات المحاسبية والأصناف والعملاء والموردين والديون وحركات الصندوق والمصاريف والإعدادات. لا يمكن التراجع عن العملية.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('تأكيد حذف الكل'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final prefs = await SharedPreferences.getInstance();
    final trialStartedAt = prefs.getString(_trialStartedAtKey);
    final accounts = prefs.getStringList(_accountsStorageKey);
    // هوية الجهاز تخص تثبيت التطبيق، وليست بيانات النشاط؛ نحافظ عليها
    // حتى لا يتغير مصدر العمليات المعلقة أو هوية الجهاز بعد تصفير الدفاتر.
    final syncDeviceId = prefs.getString('sync_device_id');
    const blankWorkspaceKey = 'business_accounting_blank_workspace_v1';
    await prefs.clear();
    if (trialStartedAt != null)
      await prefs.setString(_trialStartedAtKey, trialStartedAt);
    if (accounts != null)
      await prefs.setStringList(_accountsStorageKey, accounts);
    if (syncDeviceId != null && syncDeviceId.isNotEmpty) {
      await prefs.setString('sync_device_id', syncDeviceId);
    }
    await prefs.setBool(blankWorkspaceKey, true);
    setState(() {
      for (final key in data.keys) {
        data[key] = <Map<String, dynamic>>[];
      }
      settings = defaultSettings();
      tabHistory.clear();
      tab = 0;
    });
    await saveData();
    msg('تم تصفير كافة البيانات. يمكنك البدء من جديد.');
  }

  Future<void> editDisplaySettings() async {
    if (!hasPagePermission(16)) {
      msg('ليس لديك صلاحية لتنفيذ هذه العملية');
      return;
    }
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
        '#${color.toARGB32().toRadixString(16).substring(2).toUpperCase()}';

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
                      'فحمي',
                      'أسود',
                      'رمادي',
                      'أزرق',
                      'أخضر',
                      'بني',
                    ]),
                    const SizedBox(height: 14),
                    Text(
                      'لون خط النصوص',
                      style: Theme.of(dialogContext).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    colorChoices('bodyColor', [
                      'فحمي',
                      'أسود',
                      'رمادي',
                      'أزرق',
                      'أخضر',
                      'بني',
                    ]),
                    const SizedBox(height: 14),
                    Text(
                      'خلفية البرنامج',
                      style: Theme.of(dialogContext).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    colorChoices('backgroundColor', [
                      'أبيض',
                      'عاجي',
                      'رمادي فاتح',
                      'أزرق فاتح',
                      'أخضر فاتح',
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
                                fontSize: (draft['headingFontSize'] as num)
                                    .toDouble(),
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
                                fontSize: (draft['bodyFontSize'] as num)
                                    .toDouble(),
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
                    settings['displaySettings'] = Map<String, dynamic>.from(
                      draft,
                    );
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

  Future<void> _openLocalAccountsManagement() async {
    final prefs = await SharedPreferences.getInstance();
    List<Map<String, dynamic>> accounts = (prefs.getStringList(_accountsStorageKey) ?? <String>[])
        .map((raw) {
          try {
            return Map<String, dynamic>.from(jsonDecode(raw) as Map);
          } catch (_) {
            return <String, dynamic>{};
          }
        })
        .where((account) => account.isNotEmpty)
        .toList();
    if (!mounted) return;
    bool backupConfirmed = false;
    final keepIndexByName = <String, int>{};
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, refreshDialog) {
          final currentUsername = _normalizeLocalAccountUsername(authenticatedUsername.value);
          final counts = <String, int>{};
          for (final account in accounts) {
            final name = _normalizeLocalAccountUsername(account['username']);
            if (name.isNotEmpty) counts[name] = (counts[name] ?? 0) + 1;
          }
          final duplicateCount = counts.values.where((count) => count > 1).length;
          final firstIndexByName = <String, int>{};
          for (var i = 0; i < accounts.length; i++) {
            final name = _normalizeLocalAccountUsername(accounts[i]['username']);
            if (name.isNotEmpty) firstIndexByName.putIfAbsent(name, () => i);
          }
          for (final entry in firstIndexByName.entries) {
            keepIndexByName.putIfAbsent(entry.key, () => entry.value);
          }
          return AlertDialog(
            title: const Text('إدارة الحسابات المحلية'),
            content: SizedBox(
              width: 520,
              height: MediaQuery.sizeOf(context).height * 0.62,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'تعرض هذه الصفحة حسابات الدخول المحفوظة على هذا الهاتف فقط. حذف سجل الحساب لا يحذف بيانات النشاط أو الفواتير أو الحركات المرتبطة به. عند تكرار الاسم اختر السجل الذي تريد الاحتفاظ به أولاً.',
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Text('عدد الحسابات: ${accounts.length} • أسماء مكررة: $duplicateCount'),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: backupConfirmed,
                    onChanged: (value) => refreshDialog(() => backupConfirmed = value == true),
                    title: const Text('أنشأت نسخة احتياطية قبل حذف أي حساب'),
                    controlAffinity: ListTileControlAffinity.leading,
                  ),
                  const Divider(),
                  Flexible(
                    child: accounts.isEmpty
                        ? const Center(child: Text('لا توجد حسابات محلية محفوظة.'))
                        : ListView.builder(
                            shrinkWrap: true,
                            itemCount: accounts.length,
                            itemBuilder: (context, index) {
                              final account = accounts[index];
                              final username = _normalizeLocalAccountUsername(account['username']);
                              final role = account['role']?.toString() == 'manager' ? 'مدير' : 'موظف';
                              final isDuplicate = username.isNotEmpty && (counts[username] ?? 0) > 1;
                              final isCurrent = username == currentUsername;
                              final keepIndex = keepIndexByName[username] ?? index;
                              final isKeepRecord = isDuplicate && index == keepIndex;
                              final canDelete = backupConfirmed &&
                                  (isDuplicate ? !isKeepRecord : !isCurrent);
                              final employeeCount = accounts.where((candidate) =>
                                candidate['role']?.toString() == 'employee' &&
                                _normalizeLocalAccountUsername(candidate['managerUsername']) == username
                              ).length;
                              return Card(
                                margin: const EdgeInsets.symmetric(vertical: 3),
                                child: ListTile(
                                  leading: Icon(
                                    isDuplicate ? Icons.warning_amber_rounded :
                                      (role == 'مدير' ? Icons.admin_panel_settings : Icons.person_outline),
                                    color: isDuplicate ? Colors.orange : null,
                                  ),
                                  title: Text(username.isEmpty ? 'اسم مستخدم غير صالح' : username,
                                    textDirection: TextDirection.ltr,
                                    textAlign: TextAlign.right,
                                  ),
                                  subtitle: Text(
                                    '$role • ${account['active'] == false ? 'معطّل' : 'نشط'}'
                                    '${isDuplicate ? ' • اسم مكرر' : ''}'
                                    '${role == 'مدير' ? ' • الموظفون المرتبطون: $employeeCount' : ''}'
                                    '${isCurrent ? ' • الحساب الحالي' : ''}',
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (isDuplicate)
                                        IconButton(
                                          tooltip: isKeepRecord
                                              ? 'السجل المحدد للاحتفاظ به'
                                              : 'اختيار هذا السجل للاحتفاظ به',
                                          icon: Icon(
                                            isKeepRecord
                                                ? Icons.radio_button_checked
                                                : Icons.radio_button_unchecked,
                                            color: isKeepRecord ? Colors.green : null,
                                          ),
                                          onPressed: username == currentUsername || isKeepRecord
                                              ? null
                                              : () => refreshDialog(
                                                    () => keepIndexByName[username] = index,
                                                  ),
                                        ),
                                      IconButton(
                                        tooltip: isDuplicate
                                            ? (isKeepRecord ? 'هذا السجل المحدد للاحتفاظ به' : 'حذف السجل المكرر')
                                            : (isCurrent ? 'لا يمكن حذف الحساب المستخدم حالياً' : 'حذف سجل الحساب'),
                                        icon: const Icon(Icons.delete_outline, color: Colors.red),
                                        onPressed: !canDelete ? null : () async {
                                            final confirmed = await showDialog<bool>(
                                              context: dialogContext,
                                              builder: (confirmContext) => AlertDialog(
                                                title: const Text('تأكيد حذف الحساب'),
                                                content: Text(
                                                  'هل تريد حذف سجل الدخول للحساب "$username"؟ لن تُحذف بيانات النشاط أو الفواتير أو الحركات. إذا كان الحساب مديراً، ستبقى مساحة عمله وبياناتها محفوظة وقد لا يمكن الوصول إليها دون حساب بديل.',
                                                ),
                                                actions: [
                                                  TextButton(onPressed: () => Navigator.pop(confirmContext, false), child: const Text('إلغاء')),
                                                  FilledButton(
                                                    style: FilledButton.styleFrom(backgroundColor: Colors.red),
                                                    onPressed: () => Navigator.pop(confirmContext, true),
                                                    child: const Text('حذف الحساب'),
                                                  ),
                                                ],
                                              ),
                                            );
                                            if (confirmed != true) return;
                                            final latest = prefs.getStringList(_accountsStorageKey) ?? <String>[];
                                            final targetFingerprint = jsonEncode(account);
                                            final targetIndex = latest.indexWhere((raw) {
                                              try {
                                                final entry = Map<String, dynamic>.from(jsonDecode(raw) as Map);
                                                return jsonEncode(entry) == targetFingerprint;
                                              } catch (_) {
                                                return false;
                                              }
                                            });
                                            if (targetIndex < 0) {
                                              if (dialogContext.mounted) {
                                                ScaffoldMessenger.of(context).showSnackBar(
                                                  const SnackBar(content: Text('تغيرت قائمة الحسابات. حدّث الصفحة وحاول مجدداً.')),
                                                );
                                              }
                                              return;
                                            }
                                            latest.removeAt(targetIndex);
                                            final saved = await prefs.setStringList(
                                              _accountsStorageKey,
                                              latest,
                                            );
                                            if (!saved) {
                                              if (dialogContext.mounted) {
                                                ScaffoldMessenger.of(context).showSnackBar(
                                                  const SnackBar(content: Text('فشل حذف الحساب، لم يتم حفظ التغيير.')),
                                                );
                                              }
                                              return;
                                            }
                                            refreshDialog(() {
                                              accounts = latest.map((raw) {
                                                try { return Map<String, dynamic>.from(jsonDecode(raw) as Map); }
                                                catch (_) { return <String, dynamic>{}; }
                                              }).where((entry) => entry.isNotEmpty).toList();
                                              backupConfirmed = false;
                                              keepIndexByName.clear();
                                            });
                                            if (dialogContext.mounted) {
                                              ScaffoldMessenger.of(context).showSnackBar(
                                                const SnackBar(content: Text('تم حذف سجل الحساب المحلي. بقيت بيانات النشاط محفوظة.')),
                                              );
                                            }
                                          },
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إغلاق')),
            ],
          );
        },
      ),
    );
  }

  Widget settingsPage() {
    final isManager = authenticatedRole.value == 'manager';

    Widget settingsCard({
      required IconData icon,
      required String title,
      String? subtitle,
      required List<Widget> children,
    }) {
      return Card(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        child: Column(
          children: [
            ListTile(
              leading: Icon(icon),
              title: Text(title),
              subtitle: subtitle == null ? null : Text(subtitle),
            ),
            ...children,
          ],
        ),
      );
    }

    Widget navigationTile({
      required String title,
      String? subtitle,
      required IconData icon,
      required VoidCallback onTap,
    }) {
      return ListTile(
        title: Text(title),
        subtitle: subtitle == null ? null : Text(subtitle),
        trailing: Icon(icon),
        onTap: onTap,
      );
    }

    void openBluetoothSync() {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => BluetoothSyncPage(
            service: _bluetoothSync,
            isManager: isManager,
            peerAddressKey: _syncPreferenceKey('manager_address'),
            managerServerEnabledKey: _syncPreferenceKey('manager_server_enabled'),
            onSyncNow: _manualSyncNow,
          ),
        ),
      );
    }

    void openSyncConflicts() {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => SyncConflictReviewPage(
            conflicts: data['syncConflicts'] ?? <Map<String, dynamic>>[],
            onResolve: _resolveSyncConflict,
          ),
        ),
      );
    }

    void openTrustedDevices() {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => TrustedBluetoothDevicesPage(
            onRevoke: _revokeTrustedSyncDevice,
            onRename: _renameWorkspaceDevice,
            onPermissionsChanged: _updateWorkspaceDevicePermissions,
            permissionLabels: _pagePermissionLabels,
            storageKey: _syncPreferenceKey('trusted_bluetooth_devices'),
            registryStorageKey: _syncPreferenceKey('workspace_devices'),
          ),
        ),
      );
    }

    void showAboutApplication() {
      showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('حول التطبيق'),
          content: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'النظام المحاسبي',
                textAlign: TextAlign.center,
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
              ),
              SizedBox(height: 8),
              Text('رقم النسخة: 1.0.0'),
              SizedBox(height: 12),
              Text(
                'لطلب كود التنشيط التواصل على الرقم 0986027647',
                textAlign: TextAlign.center,
              ),
              SizedBox(height: 12),
              Text('Produced by Ammar Ali', textAlign: TextAlign.center),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      );
    }

    return ListView(
      children: [
        heading('الإعدادات', 'إعدادات التطبيق وإدارة الاتصال والطباعة'),
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          child: Column(
            children: [
              if (isManager)
                ListTile(
                  leading: const Icon(Icons.manage_accounts),
                  title: const Text('إدارة الموظفين'),
                  subtitle: const Text(
                    'عرض الموظفين المعتمدين وتعطيل حساباتهم أو تعديل صلاحياتهم',
                  ),
                  onTap: () => showDialog(
                    context: context,
                    builder: (_) => UserManagementDialog(
                      onLinkNewDevice: _prepareEmployeeDeviceReplacement,
                      onDeleteEmployee: _deleteManagedEmployeeAccount,
                    ),
                  ),
                ),
            ],
          ),
        ),
        settingsCard(
          icon: Icons.bluetooth_connected,
          title: 'إعدادات الاتصال',
          subtitle: 'المزامنة والأجهزة المرتبطة بين أجهزة النشاط التجاري',
          children: [
            navigationTile(
              title: 'إعدادات المزامنة',
              subtitle: 'الاتصال بجهاز المدير أو أجهزة الموظفين ومزامنة البيانات',
              icon: Icons.chevron_left,
              onTap: openBluetoothSync,
            ),
            navigationTile(
              title: 'تعارضات المزامنة',
              subtitle:
                  'تعارضات غير محسومة: ${(data['syncConflicts'] ?? []).where((c) => c['status'] == 'unresolved').length}',
              icon: Icons.chevron_left,
              onTap: openSyncConflicts,
            ),
            if (isManager)
              navigationTile(
                title: 'الأجهزة الموثوقة',
                subtitle: 'عرض الأجهزة المعتمدة وإلغاء صلاحية أي جهاز',
                icon: Icons.chevron_left,
                onTap: openTrustedDevices,
              ),
          ],
        ),
        if (isManager) ...[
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
          settingsCard(
            icon: Icons.print_outlined,
            title: 'إعدادات الطباعة',
            subtitle: 'إعداد الطابعة وتنسيق الفواتير والتقارير',
            children: [
              navigationTile(
                title: 'إعدادات الطابعة',
                subtitle:
                    settings['invoicePrinterName']?.toString().trim().isNotEmpty == true
                        ? 'الطابعة المحددة: ${settings['invoicePrinterName']}'
                        : 'اختيار طريقة الطباعة والبحث عن الطابعات القريبة',
                icon: Icons.chevron_left,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => PrinterConnectionSettingsPage(
                      initialSettings: Map<String, dynamic>.from(settings),
                      onSave: (values) async {
                        settings.addAll(values);
                        await saveData();
                        if (mounted) setState(() {});
                      },
                    ),
                  ),
                ),
              ),
              navigationTile(
                title: 'إعدادات طباعة الفواتير',
                subtitle: 'تعديل رأس الفاتورة وتذييلها وأحجام الخطوط وتنسيق الورق',
                icon: Icons.chevron_left,
                onTap: editInvoicePrintSettings,
              ),
              navigationTile(
                title: 'إعدادات طباعة التقارير',
                subtitle: 'تعديل رأس التقارير وتذييلها وتنسيقها',
                icon: Icons.chevron_left,
                onTap: editReportPrintSettings,
              ),
            ],
          ),
          settingsCard(
            icon: Icons.tune,
            title: 'الإعدادات العامة',
            subtitle: 'بيانات النشاط التجاري والوحدات والإعدادات الأساسية',
            children: [
              navigationTile(
                title: 'تعديل الإعدادات العامة',
                icon: Icons.chevron_left,
                onTap: editGeneralSettings,
              ),
              navigationTile(
                title: 'تخصيص وحدة القياس',
                subtitle: units.join(' • '),
                icon: Icons.chevron_left,
                onTap: editUnitsSetting,
              ),
              navigationTile(
                title: 'تعديل بيانات النشاط التجاري',
                subtitle: '${settings['storeName'] ?? 'اسم النشاط التجاري'} • ${settings['storePhone'] ?? ''}',
                icon: Icons.chevron_left,
                onTap: editStoreDetails,
              ),
              const Divider(height: 1),
              const ListTile(
                title: Text('إعدادات الأسبوع'),
                subtitle: Text('تحديد اليوم الذي تبدأ منه الفترات الأسبوعية في التقارير والملخصات'),
              ),
              ListTile(
                title: const Text('بداية الأسبوع'),
                trailing: SizedBox(
                  width: 145,
                  child: searchableDropdownField(
                    value: ['السبت', 'الأحد', 'الاثنين'].contains(settings['weekStartDay'])
                        ? settings['weekStartDay'].toString()
                        : 'الاثنين',
                    options: const ['السبت', 'الأحد', 'الاثنين'],
                    decoration: const InputDecoration(isDense: true, border: InputBorder.none),
                    onChanged: (value) async {
                      if (value == null) return;
                      setState(() => settings['weekStartDay'] = value);
                      await saveData();
                      msg('تم حفظ بداية الأسبوع: $value');
                    },
                  ),
                ),
              ),
              const Divider(height: 1),
              const ListTile(
                title: Text('إعدادات الفواتير'),
                subtitle: Text('تحديد طريقة الدفع الافتراضية للفواتير الجديدة'),
              ),
              ListTile(
                title: const Text('طريقة الدفع الافتراضية للمشتريات'),
                trailing: SizedBox(
                  width: 145,
                  child: searchableDropdownField(
                    value: ['نقدي', 'آجل'].contains(settings['defaultPurchasePayment'])
                        ? settings['defaultPurchasePayment'].toString()
                        : 'نقدي',
                    options: const ['نقدي', 'آجل'],
                    decoration: const InputDecoration(isDense: true, border: InputBorder.none),
                    onChanged: (value) async {
                      if (value == null) return;
                      setState(() => settings['defaultPurchasePayment'] = value);
                      await saveData();
                    },
                  ),
                ),
              ),
              ListTile(
                title: const Text('طريقة القبض الافتراضية للمبيعات'),
                trailing: SizedBox(
                  width: 145,
                  child: searchableDropdownField(
                    value: ['نقدي', 'آجل'].contains(settings['defaultSalePayment'])
                        ? settings['defaultSalePayment'].toString()
                        : 'نقدي',
                    options: const ['نقدي', 'آجل'],
                    decoration: const InputDecoration(isDense: true, border: InputBorder.none),
                    onChanged: (value) async {
                      if (value == null) return;
                      setState(() => settings['defaultSalePayment'] = value);
                      await saveData();
                    },
                  ),
                ),
              ),
            ],
          ),
          settingsCard(
            icon: Icons.account_balance,
            title: 'إعدادات الحسابات',
            subtitle: 'إعدادات الحسابات والنسخ الاحتياطي والاستعادة',
            children: [
              navigationTile(
                title: 'إدارة الحسابات المحلية',
                subtitle: 'عرض الحسابات القديمة والمكررة وحذف سجل الحساب يدوياً',
                icon: Icons.chevron_left,
                onTap: _openLocalAccountsManagement,
              ),
              navigationTile(
                title: 'النسخ الاحتياطي والاستعادة',
                subtitle: 'النسخ الجديدة تشمل الإعدادات، والنسخ القديمة تبقى قابلة للاستعادة',
                icon: Icons.chevron_left,
                onTap: () => changeTab(15, keepPrevious: true),
              ),
            ],
          ),
          settingsCard(
            icon: Icons.lock_outline,
            title: 'إعدادات الحماية',
            subtitle: 'حماية عمليات الصندوق والبيانات',
            children: [
              navigationTile(
                title: _cashPasswordIsConfigured()
                    ? 'تغيير كلمة سر الصندوق'
                    : 'تعيين كلمة سر الصندوق',
                icon: Icons.chevron_left,
                onTap: setCashPassword,
              ),
              ListTile(
                leading: const Icon(Icons.delete_forever, color: Colors.red),
                title: const Text('تصفير البيانات', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
                subtitle: const Text('حذف جميع بيانات التطبيق بعد التحقق من كلمة المرور والتأكيد النهائي'),
                trailing: const Icon(Icons.chevron_left),
                onTap: clearAllData,
              ),
            ],
          ),
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            child: ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('حول التطبيق'),
              trailing: const Icon(Icons.chevron_left),
              onTap: showAboutApplication,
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
          subtitle: 'فواتير مشتريات الأصناف والمواد',
          keyName: 'purchases',
          fields: const [
            'type',
            'quantity',
            'unit',
            'price',
            'total',
            'payment',
            'date',
          ],
          onAdd: addPurchase,
        );

      case 2:
        return inventoryPage();

      case 3:
      case 4:
      case 5:
        return const SizedBox.shrink();

      case 6:
        return recordsPage(
          title: 'المبيعات',
          subtitle: 'فواتير البيع النقدي والآجل',
          keyName: 'sales',
          fields: const [
            'type',
            'quantity',
            'unit',
            'price',
            'total',
            'payment',
            'date',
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
          subtitle: 'بيانات الأصناف والوحدات والتصنيفات',
          keyName: 'items',
          fields: const ['type', 'unit', 'purchasePrice', 'salePrice'],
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
    if (retiredLegacyPages.contains(index)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('هذه الصفحة غير متاحة في النظام العام.')),
      );
      return;
    }
    if (!hasPagePermission(index)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ليس لديك صلاحية لفتح هذه الصفحة.')),
      );
      return;
    }
    if (index == tab) return;
    _scaffoldKey.currentState?.closeDrawer();
    // احتفظ بمسار التنقل حتى يعمل زر الرجوع بين الصفحات، وليس إلى الرئيسية فقط.
    if (tabHistory.isEmpty || tabHistory.last != tab) {
      tabHistory.add(tab);
    }
    setState(() => tab = index);
  }

  void goBackWithinApp() {
    if (tab == 0) return;
    // Main navigation entries are sibling sections, not a browsing history.
    // Back from a section therefore returns one level to the home dashboard.
    tabHistory.clear();
    setState(() => tab = 0);
  }

  Future<void> _showLicenseActivation() async {
    Navigator.pop(context);
    final tokenController = TextEditingController();
    String deviceId = '';
    String message = '';
    bool activating = false;
    try {
      deviceId = (await const AndroidId().getId())?.trim() ?? '';
    } catch (_) {}
    if (!mounted) {
      tokenController.dispose();
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, refreshDialog) => AlertDialog(
          title: const Text('تنشيط التطبيق'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('معرّف الجهاز'),
                const SizedBox(height: 6),
                SelectableText(
                  deviceId.isEmpty ? 'تعذر قراءة معرّف الجهاز' : deviceId,
                  textDirection: TextDirection.ltr,
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: deviceId.isEmpty
                        ? null
                        : () =>
                              Clipboard.setData(ClipboardData(text: deviceId)),
                    icon: const Icon(Icons.copy),
                    label: const Text('نسخ المعرّف'),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: tokenController,
                  minLines: 2,
                  maxLines: 4,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(
                    labelText: 'رمز التنشيط الدائم',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (message.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      message,
                      style: TextStyle(
                        color: permanentLicenseActive.value
                            ? Colors.green
                            : Colors.orange,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: activating ? null : () => Navigator.pop(dialogContext),
              child: const Text('إغلاق'),
            ),
            FilledButton.icon(
              onPressed: activating
                  ? null
                  : () async {
                      if (deviceId.isEmpty ||
                          tokenController.text.trim().isEmpty) {
                        refreshDialog(
                          () => message = deviceId.isEmpty
                              ? 'تعذر قراءة معرّف الجهاز.'
                              : 'أدخل رمز التنشيط أولاً.',
                        );
                        return;
                      }
                      refreshDialog(() {
                        activating = true;
                        message = '';
                      });
                      final token = tokenController.text.trim();
                      final valid = await _verifyPermanentLicense(
                        token,
                        deviceId,
                      );
                      if (valid) {
                        await _licenseSecureStorage.write(
                          key: _licenseStorageKey,
                          value: token,
                        );
                        permanentLicenseActive.value = true;
                      }
                      refreshDialog(() {
                        activating = false;
                        message = valid
                            ? 'تم تنشيط التطبيق بنجاح على هذا الجهاز.'
                            : (_licensePublicKeyB64.isEmpty
                                  ? 'لم يُضبط المفتاح العام في إعدادات البناء.'
                                  : 'رمز التنشيط غير صحيح أو لا يخص هذا الجهاز.');
                      });
                    },
              icon: activating
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.verified_user),
              label: const Text('تنشيط'),
            ),
          ],
        ),
      ),
    );
    tokenController.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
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
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('البقاء'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('خروج'),
              ),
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
        drawer: tab == 0
            ? Drawer(
                child: SafeArea(
                  child: Column(
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(22),
                        color: const Color(0xFF171717),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.account_balance,
                              color: Color(0xFFD8BC7B),
                              size: 38,
                            ),
                            SizedBox(height: 10),
                            Text(
                              (settings['storeName'] ?? 'النشاط التجاري')
                                  .toString(),
                              style: TextStyle(
                                color: Color(0xFFD8BC7B),
                                fontSize: 22,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              'إدارة النشاط التجاري والمحاسبة',
                              style: TextStyle(color: Colors.white70),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: ListView(
                          children: [
                            // عناصر التنقل وخيارات أسفل القائمة تتحرك جميعها ضمن تمرير واحد.
                            ...drawerPageOrder
                                .where(hasPagePermission)
                                .map(
                                  (pageIndex) => ListTile(
                                    selected: tab == pageIndex,
                                    leading: Icon(pageIcons[pageIndex]),
                                    title: Text(pageNames[pageIndex]),
                                    onTap: () => changeTab(pageIndex),
                                  ),
                                ),
                            ValueListenableBuilder<bool>(
                              valueListenable: permanentLicenseActive,
                              builder: (context, isActive, child) => isActive
                                  ? const SizedBox.shrink()
                                  : ListTile(
                                      leading: const Icon(
                                        Icons.verified_user_outlined,
                                      ),
                                      title: const Text('تنشيط التطبيق'),
                                      onTap: _showLicenseActivation,
                                    ),
                            ),
                            ListTile(
                              leading: const Icon(
                                Icons.logout,
                                color: Colors.red,
                              ),
                              title: const Text(
                                'تسجيل الخروج',
                                style: TextStyle(color: Colors.red),
                              ),
                              onTap: () {
                                _scaffoldKey.currentState?.closeDrawer();
                                authLogoutSignal.value++;
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              )
            : null,
        body: hasPagePermission(tab)
            ? buildPage()
            : const Center(child: Text('ليس لديك صلاحية لفتح هذه الصفحة.')),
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
      ),
    );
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
      initialDate: isStart ? start ?? DateTime.now() : end ?? DateTime.now(),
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
                start?.toIso8601String().substring(0, 10) ?? 'لم يتم التحديد',
              ),
              trailing: const Icon(Icons.calendar_month),
              onTap: () => chooseDate(true),
            ),
            const Divider(),
            ListTile(
              title: const Text('إلى تاريخ'),
              subtitle: Text(
                end?.toIso8601String().substring(0, 10) ?? 'لم يتم التحديد',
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
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('حسناً'),
                          ),
                        ],
                      ),
                    );
                    return;
                  }

                  if (end!.isBefore(start!)) {
                    showDialog<void>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        content: const Text(
                          'تاريخ النهاية يجب أن يكون بعد البداية',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('حسناً'),
                          ),
                        ],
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
  final bool isBarcode;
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
    this.isBarcode = false,
    this.initial,
    this.options,
    this.required = true,
    this.isDate = false,
    this.visibleWhenKey,
    this.visibleWhenValue,
    this.onAdd,
  });
}
