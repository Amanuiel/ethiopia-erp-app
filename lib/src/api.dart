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

sealed class Status {}

class Active extends Status {
  Active(this.company);
  final Company company;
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
  static Future<(String token, Company company)> resolve(String identifier) async {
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
      return (body['device_token'] as String, Company.fromJson(body['company'] as Map<String, dynamic>));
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
          return Active(Company.fromJson(body['company'] as Map<String, dynamic>));
        case 'disabled':
          return Disabled(msg);
        default:
          return SignedOut(msg);
      }
    } catch (_) {
      return Offline();
    }
  }

  static Map<String, dynamic> _json(String s) {
    try {
      final v = jsonDecode(s);
      return v is Map<String, dynamic> ? v : {};
    } catch (_) {
      return {};
    }
  }
}
