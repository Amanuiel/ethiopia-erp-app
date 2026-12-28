import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

import 'models.dart';

/// Everything the app remembers, kept in the phone's secure storage.
class Store {
  static const _s = FlutterSecureStorage();

  static Future<String> deviceUuid() async {
    var id = await _s.read(key: 'device_uuid');
    if (id == null) {
      id = const Uuid().v4();
      await _s.write(key: 'device_uuid', value: id);
    }
    return id;
  }

  static Future<String?> token() => _s.read(key: 'device_token');

  static Future<Company?> company() async {
    final raw = await _s.read(key: 'company');
    if (raw == null) return null;
    try {
      return Company.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveSession(String token, Company c) async {
    await _s.write(key: 'device_token', value: token);
    await _s.delete(key: 'developer');
    await _s.delete(key: 'roam');
    await _s.delete(key: 'companies');
    await saveCompany(c);
  }

  static Future<void> saveCompany(Company c) => _s.write(key: 'company', value: jsonEncode(c.toJson()));

  /// The server-defined settings menu, kept so the sheet works offline too.
  static Future<void> saveShellMenu(List<ShellMenuItem> items) =>
      _s.write(key: 'shell_menu', value: jsonEncode(items.map((e) => e.toJson()).toList()));

  static Future<List<ShellMenuItem>> shellMenu() async {
    final raw = await _s.read(key: 'shell_menu');
    if (raw == null) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list.whereType<Map<String, dynamic>>().map(ShellMenuItem.fromJson).toList();
    } catch (_) {
      return [];
    }
  }

  /// Whether the agent accepted the tracking consent on this phone.
  static Future<bool> agentConsented() async => (await _s.read(key: 'agent_consent')) == '1';

  static Future<void> setAgentConsented(bool v) =>
      v ? _s.write(key: 'agent_consent', value: '1') : _s.delete(key: 'agent_consent');

  // --- Developer session: no single company, a list of ERPs to pick from. ---

  static Future<bool> isDeveloper() async => (await _s.read(key: 'developer')) == '1';

  /// A multi-ERP (non-developer) user: a scoped picker, each ERP site-locked.
  static Future<bool> isRoam() async => (await _s.read(key: 'roam')) == '1';

  static Future<List<Company>> companies() async {
    final raw = await _s.read(key: 'companies');
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .whereType<Map<String, dynamic>>()
          .map(Company.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> saveDeveloper(String token, List<Company> companies) async {
    await _s.write(key: 'device_token', value: token);
    await _s.write(key: 'developer', value: '1');
    await _s.delete(key: 'roam');
    await _s.write(key: 'companies', value: jsonEncode(companies.map((c) => c.toJson()).toList()));
  }

  /// Multi-ERP user session: a scoped list of ERPs to pick from, each site-locked.
  static Future<void> saveRoam(String token, List<Company> companies) async {
    await _s.write(key: 'device_token', value: token);
    await _s.write(key: 'roam', value: '1');
    await _s.delete(key: 'developer');
    await _s.write(key: 'companies', value: jsonEncode(companies.map((c) => c.toJson()).toList()));
  }

  /// Keep the developer's ERP list fresh across launches (server is source of truth).
  static Future<void> saveCompanies(List<Company> companies) =>
      _s.write(key: 'companies', value: jsonEncode(companies.map((c) => c.toJson()).toList()));

  /// The server upgraded this phone to multi-ERP (its person was granted another ERP):
  /// remember that + the ERP list, keeping the existing token and last-open company.
  static Future<void> promoteToRoam(List<Company> companies) async {
    await _s.write(key: 'roam', value: '1');
    await _s.delete(key: 'developer');
    await saveCompanies(companies);
  }

  /// The server folded this phone back to a single ERP: drop any switch session.
  static Future<void> demoteToSingle(Company c) async {
    await _s.delete(key: 'developer');
    await _s.delete(key: 'roam');
    await _s.delete(key: 'companies');
    await saveCompany(c);
  }

  /// Forget the company (keeps the device id, so the server still knows this phone).
  static Future<void> clearSession() async {
    await _s.delete(key: 'device_token');
    await _s.delete(key: 'company');
    await _s.delete(key: 'developer');
    await _s.delete(key: 'roam');
    await _s.delete(key: 'companies');
  }

  static Future<bool> appLock() async => (await _s.read(key: 'app_lock')) == '1';
  static Future<void> setAppLock(bool on) => _s.write(key: 'app_lock', value: on ? '1' : '0');

  // --- Fingerprint ERP login: the user's ERP email + password, kept per ERP host in the
  // phone's secure storage (Keychain / Keystore) so a fingerprint can sign them in. ---

  static String _loginKey(String host) => 'erp_login:$host';

  static Future<void> saveErpLogin(String host, String email, String password) =>
      _s.write(key: _loginKey(host), value: jsonEncode({'email': email, 'password': password}));

  static Future<Map<String, String>?> erpLogin(String host) async {
    final raw = await _s.read(key: _loginKey(host));
    if (raw == null) return null;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final email = m['email'] as String?;
      final password = m['password'] as String?;
      if (email == null || password == null) return null;
      return {'email': email, 'password': password};
    } catch (_) {
      return null;
    }
  }

  static Future<bool> hasErpLogin(String host) async => (await _s.read(key: _loginKey(host))) != null;

  static Future<void> clearErpLogin(String host) => _s.delete(key: _loginKey(host));
}
