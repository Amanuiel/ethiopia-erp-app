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

/// One item in the app's settings sheet, defined by the server (config/appshell.php)
/// and delivered on /status. Tapping it opens a page in the WebView: a server page
/// resolved via /app-link/{link}, or a fixed [url]. Server-driven so new in-app
/// features need no store release.
class ShellMenuItem {
  ShellMenuItem({
    required this.key,
    required this.title,
    this.subtitle,
    this.icon = 'link',
    this.link,
    this.url,
  });

  final String key;
  final String title;
  final String? subtitle;
  final String icon;
  final String? link; // a named /app-link target (needs a fresh signed URL)
  final String? url; // a fixed URL to open directly

  factory ShellMenuItem.fromJson(Map<String, dynamic> j) => ShellMenuItem(
        key: j['key'] as String,
        title: j['title'] as String,
        subtitle: j['subtitle'] as String?,
        icon: (j['icon'] as String?) ?? 'link',
        link: j['link'] as String?,
        url: j['url'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'key': key,
        'title': title,
        'subtitle': subtitle,
        'icon': icon,
        'link': link,
        'url': url,
      };
}

/// Whether this phone should run the Play-safe agent collectors, from /status.
/// Off unless the agent's company is enrolled, so the shared app never tracks
/// other clients' users.
class AgentConfig {
  AgentConfig({required this.tracking, this.collect = const [], this.locationInterval = 120, this.pingInterval = 300});

  final bool tracking;
  final List<String> collect; // e.g. ['location','device','presence']
  final int locationInterval; // seconds
  final int pingInterval; // seconds

  bool collects(String key) => collect.contains(key);

  static AgentConfig off() => AgentConfig(tracking: false);

  factory AgentConfig.fromJson(Map<String, dynamic>? j) {
    if (j == null) return AgentConfig.off();
    return AgentConfig(
      tracking: j['tracking'] == true,
      collect: (j['collect'] as List?)?.whereType<String>().toList() ?? const [],
      locationInterval: (j['location_interval'] as num?)?.toInt() ?? 120,
      pingInterval: (j['ping_interval'] as num?)?.toInt() ?? 300,
    );
  }
}
