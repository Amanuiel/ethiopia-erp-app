import 'package:flutter/material.dart';

/// A client company and where its ERP lives, as sent by erpapp.amanueltilahun.com.
class Company {
  Company({
    required this.id,
    required this.name,
    required this.erpUrl,
    required this.erpHost,
    required this.loginUrl,
    this.logoUrl,
    required this.primary,
    required this.secondary,
  });

  final int id;
  final String name;
  final String erpUrl;
  final String erpHost;
  final String loginUrl;
  final String? logoUrl;
  final Color primary;
  final Color secondary;

  factory Company.fromJson(Map<String, dynamic> j) => Company(
        id: j['id'] as int,
        name: j['name'] as String,
        erpUrl: j['erp_url'] as String,
        erpHost: (j['erp_host'] as String?) ?? Uri.parse(j['erp_url'] as String).host,
        loginUrl: j['login_url'] as String,
        logoUrl: j['logo_url'] as String?,
        primary: _hex(j['primary_color'] as String?, const Color(0xFF1D4ED8)),
        secondary: _hex(j['secondary_color'] as String?, const Color(0xFF0F172A)),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'erp_url': erpUrl,
        'erp_host': erpHost,
        'login_url': loginUrl,
        'logo_url': logoUrl,
        'primary_color': _toHex(primary),
        'secondary_color': _toHex(secondary),
      };

  /// True when [uri] belongs to this company's ERP (same host or a subdomain of it).
  bool owns(Uri uri) => uri.host == erpHost || uri.host.endsWith('.$erpHost');

  static Color _hex(String? v, Color fallback) {
    if (v == null || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(v)) return fallback;
    return Color(int.parse('FF${v.substring(1)}', radix: 16));
  }

  static String _toHex(Color c) =>
      '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
}
