import 'dart:convert';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

import 'models.dart';
import 'store.dart';

const apiBase = 'https://erpapp.amanueltilahun.com/api/v1';

class ApiException implements Exception {
  ApiException(this.code, this.message, {this.lockedCompany});
  final String code;
  final String message;
  final Company? lockedCompany;
  @override
  String toString() => message;
}

/// Outcome of a successful sign-in: a normal user gets one company; a developer
/// (allowlisted on the server) gets the full list of ERPs to choose from.
sealed class ResolveResult {
  ResolveResult(this.token);
  final String token;
}

class CompanyResult extends ResolveResult {
  CompanyResult(super.token, this.company);
  final Company company;
}

class DeveloperResult extends ResolveResult {
  DeveloperResult(super.token, this.companies);
  final List<Company> companies;
}

/// A normal user who has been granted more than one ERP: they get a picker of
/// just their ERPs and can switch, but each ERP stays locked to its own site.
class RoamResult extends ResolveResult {
  RoamResult(super.token, this.companies);
  final List<Company> companies;
}

sealed class Status {}

class Active extends Status {
  Active(this.company, {this.agent});
  final Company company;
  final AgentConfig? agent;
}

/// This phone is a developer device: not locked, free to open any of these ERPs.
class Developer extends Status {
  Developer(this.companies);
  final List<Company> companies;
}

/// This phone belongs to a multi-ERP user: a scoped picker of their ERPs, with
/// switching, but each ERP's WebView stays on its own site.
class Roam extends Status {
  Roam(this.companies);
  final List<Company> companies;
}

class SignedOut extends Status {
  SignedOut(this.message);
  final String message;
}

class Disabled extends Status {
  Disabled(this.message);
  final String message;
}

class Blocked extends Status {
  Blocked(this.message);
  final String message;
}

/// No network or server down: keep using the saved company.
class Offline extends Status {}

class Api {
  static Future<String> appVersion() async {
    final p = await PackageInfo.fromPlatform();
    return '${p.version}+${p.buildNumber}';
  }

  static Future<(String platform, String model)> _device() async {
    final info = DeviceInfoPlugin();
    if (Platform.isAndroid) {
      final a = await info.androidInfo;
      return ('android', '${a.manufacturer} ${a.model}'.trim());
    }
    if (Platform.isIOS) {
      final i = await info.iosInfo;
      return ('ios', i.utsname.machine);
    }
    return ('other', 'unknown');
  }

  /// Finds the user's company by email or phone and links this phone to it.
  /// A developer account instead gets every ERP to choose from, with no lock.
  static Future<ResolveResult> resolve(String identifier) async {
    final (platform, model) = await _device();
    final res = await http
        .post(Uri.parse('$apiBase/resolve'),
            headers: {'Accept': 'application/json', 'Content-Type': 'application/json'},
            body: jsonEncode({
              'identifier': identifier.trim(),
              'device_uuid': await Store.deviceUuid(),
              'platform': platform,
              'model': model,
              'app_version': await appVersion(),
            }))
        .timeout(const Duration(seconds: 20));
    final body = _json(res.body);
    if (res.statusCode == 200) {
      final token = body['device_token'] as String;
      if (body['mode'] == 'developer') {
        return DeveloperResult(token, _companies(body['companies']));
      }
      if (body['mode'] == 'multi') {
        return RoamResult(token, _companies(body['companies']));
      }
      return CompanyResult(token, Company.fromJson(body['company'] as Map<String, dynamic>));
    }
    if (res.statusCode == 429) {
      throw ApiException('rate_limited', 'Too many tries. Please wait a minute and try again.');
    }
    final locked = body['locked_company'];
    throw ApiException(
      (body['code'] as String?) ?? 'error',
      (body['message'] as String?) ?? 'Something went wrong (${res.statusCode}). Please try again.',
      lockedCompany: locked is Map<String, dynamic> ? Company.fromJson(locked) : null,
    );
  }

  /// Asks the server whether this phone is still linked, and to which company (picks up admin changes).
  static Future<Status> status() async {
    final token = await Store.token();
    if (token == null) return SignedOut('');
    try {
      final res = await http.get(Uri.parse('$apiBase/status'), headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer $token',
        'X-App-Version': await appVersion(),
      }).timeout(const Duration(seconds: 12));
      final body = _json(res.body);
      final msg = (body['message'] as String?) ?? '';
      if (res.statusCode == 401) return SignedOut(msg);
      if (res.statusCode == 403) return Blocked(msg);
      if (res.statusCode != 200) return Offline();
      switch (body['state']) {
        case 'active':
          final shell = body['shell'];
          if (shell is Map<String, dynamic>) {
            final menu = (shell['menu'] as List?)
                    ?.whereType<Map<String, dynamic>>()
                    .map(ShellMenuItem.fromJson)
                    .toList() ??
                <ShellMenuItem>[];
            await Store.saveShellMenu(menu);
          }
          final agent = body['agent'] is Map<String, dynamic> ? AgentConfig.fromJson(body['agent'] as Map<String, dynamic>) : null;
          return Active(Company.fromJson(body['company'] as Map<String, dynamic>), agent: agent);
        case 'developer':
          return Developer(_companies(body['companies']));
        case 'multi':
          return Roam(_companies(body['companies']));
        case 'disabled':
          return Disabled(msg);
        default:
          return SignedOut(msg);
      }
    } catch (_) {
      return Offline();
    }
  }

  /// A short-lived signed URL for this user's notification-settings page, which
  /// the app opens in a WebView. Null if the phone isn't linked to a user yet.
  static Future<String?> notificationSettingsUrl({int? companyId}) async {
    final token = await Store.token();
    if (token == null) return null;
    try {
      final res = await http.get(_withCompany('$apiBase/notification-settings-url', companyId), headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer $token',
      }).timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final url = _json(res.body)['url'];
        return url is String ? url : null;
      }
    } catch (_) {}
    return null;
  }

  /// Resolve a server-defined shell link (e.g. "notifications") to a short-lived
  /// signed URL the app opens in a WebView. Null if unavailable.
  static Future<String?> appLink(String target, {int? companyId}) async {
    final token = await Store.token();
    if (token == null) return null;
    try {
      final res = await http.get(_withCompany('$apiBase/app-link/$target', companyId), headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer $token',
      }).timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final url = _json(res.body)['url'];
        return url is String ? url : null;
      }
    } catch (_) {}
    return null;
  }

  /// Record the agent's consent on the server (unlocks ingestion). Returns true on success.
  static Future<bool> agentConsent(List<String> permissions) =>
      _agentPost('consent', {'permissions': permissions, 'accepted_at': DateTime.now().toUtc().toIso8601String()});

  /// Upload a batch of location fixes. Returns true if accepted.
  static Future<bool> agentLocations(List<Map<String, dynamic>> items) => _agentPost('locations', {'items': items});

  /// Upload a presence/device heartbeat.
  static Future<bool> agentPing(Map<String, dynamic> ping) => _agentPost('ping', {'items': [ping]});

  static Future<bool> _agentPost(String path, Map<String, dynamic> body) async {
    final token = await Store.token();
    if (token == null) return false;
    try {
      final res = await http.post(
        Uri.parse('$apiBase/agent/$path'),
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
          'X-App-Version': await appVersion(),
        },
        body: jsonEncode(body),
      ).timeout(const Duration(seconds: 20));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  /// Add `?company=<id>` when the caller knows which ERP is open (developer mode).
  /// The server ignores it for locked users and uses their one bound company.
  static Uri _withCompany(String url, int? companyId) => companyId == null
      ? Uri.parse(url)
      : Uri.parse(url).replace(queryParameters: {'company': '$companyId'});

  static List<Company> _companies(dynamic raw) => raw is List
      ? raw.whereType<Map<String, dynamic>>().map(Company.fromJson).toList()
      : <Company>[];

  static Map<String, dynamic> _json(String s) {
    try {
      final v = jsonDecode(s);
      return v is Map<String, dynamic> ? v : {};
    } catch (_) {
      return {};
    }
  }
}
