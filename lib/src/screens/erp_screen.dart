import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:http/http.dart' as http;
import 'package:local_auth/local_auth.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../brand.dart';
import '../models.dart';
import '../push.dart';
import '../store.dart';
import 'notification_settings_screen.dart';
import 'splash.dart';

const userAgentSuffix = 'EthiopiaERP/1.0';

/// The company's ERP inside the app, under a bar with the company's own name, logo and colour.
class ErpScreen extends StatefulWidget {
  const ErpScreen(
      {super.key,
      required this.company,
      required this.appLock,
      required this.onAppLockChanged,
      this.canSwitch = false,
      this.roamAnyHost = false,
      this.onSwitch});
  final Company company;
  final bool appLock;
  final ValueChanged<bool> onAppLockChanged;

  /// This session can switch between several ERPs: show a "Switch ERP" action
  /// that returns to the picker, and tell the server which ERP is open (?company=).
  /// True for both multi-ERP users and developers.
  final bool canSwitch;

  /// Developer only: let the WebView navigate to any host, not just this ERP's
  /// domain. Multi-ERP users stay locked to the open ERP's site (false).
  final bool roamAnyHost;
  final VoidCallback? onSwitch;

  @override
  State<ErpScreen> createState() => _ErpScreenState();
}

class _ErpScreenState extends State<ErpScreen> {
  InAppWebViewController? _web;
  late final PullToRefreshController _refresh;
  double _progress = 0;
  String? _offline; // error text when the ERP page could not load
  bool _firstLoadDone = false; // show the company splash until the ERP first appears

  // Fingerprint login: a saved ERP login for this company lets a fingerprint sign the user in.
  bool _bioLogin = false; // a login is saved for this ERP host
  bool _autoLoginTried = false; // only auto-fill once per screen, so a wrong saved login can't loop
  Map<String, String>? _pendingCapture; // credentials just typed, kept until the login succeeds

  List<ShellMenuItem> _menu = []; // settings-sheet items the server defines (last known)

  Company get c => widget.company;

  @override
  void initState() {
    super.initState();
    _refresh = PullToRefreshController(
      settings: PullToRefreshSettings(color: c.primary),
      onRefresh: () async => _web?.reload(),
    );
    Store.hasErpLogin(c.erpHost).then((v) {
      if (mounted) setState(() => _bioLogin = v);
    });
    Store.shellMenu().then((m) {
      if (mounted && m.isNotEmpty) setState(() => _menu = m);
    });
    PushService.pendingUrl.addListener(_onPush);
  }

  @override
  void dispose() {
    PushService.pendingUrl.removeListener(_onPush);
    super.dispose();
  }

  /// A notification asked to open a page: load it here if it's part of this ERP.
  /// Left pending (not consumed) until the WebView exists, so a tap at launch
  /// still lands once the ERP has loaded.
  void _onPush() {
    final raw = PushService.pendingUrl.value;
    if (raw == null || _web == null) return;
    final target = _resolvePushUrl(raw);
    if (target == null) return; // belongs to a different ERP; leave it for that one
    PushService.pendingUrl.value = null;
    _web!.loadUrl(urlRequest: URLRequest(url: WebUri.uri(target)));
  }

  Uri? _resolvePushUrl(String raw) {
    Uri uri;
    try {
      uri = Uri.parse(raw.trim());
    } catch (_) {
      return null;
    }
    if (!uri.hasScheme) uri = Uri.parse(c.erpUrl).resolve(raw.trim()); // relative path -> this ERP's origin
    return (widget.roamAnyHost || c.owns(uri)) ? uri : null;
  }

  @override
  void didUpdateWidget(covariant ErpScreen old) {
    super.didUpdateWidget(old);
    // An admin moved this user to another company: open the new ERP.
    if (old.company.erpUrl != c.erpUrl) {
      setState(() => _firstLoadDone = false); // brand the loader for the new company
      _web?.loadUrl(urlRequest: URLRequest(url: WebUri(c.loginUrl)));
    }
  }

  bool _isLoginPage(WebUri? url) {
    if (url == null) return false;
    final loginPath = Uri.parse(c.loginUrl).path;
    return url.path == loginPath || url.path.endsWith('/login');
  }

  // Watches the ERP login form and hands the typed email + password back to the app on submit.
  static const _captureScript = '''
(function(){
  if (window.__erpCap) return; window.__erpCap = true;
  document.addEventListener('submit', function(ev){
    try {
      var f = ev.target; if (!f || !f.querySelector) return;
      var p = f.querySelector('input[type=password]'); if (!p || !p.value) return;
      var e = f.querySelector('input[type=email]') || f.querySelector('input[name=email]') || f.querySelector('input[type=text]');
      if (e && e.value && window.flutter_inappwebview) {
        window.flutter_inappwebview.callHandler('erpLoginSubmit', e.value, p.value);
      }
    } catch (err) {}
  }, true);
})();
''';

  Future<void> _onPageReady(InAppWebViewController ctrl, WebUri? url) async {
    await ctrl.evaluateJavascript(source: _captureScript);

    if (_isLoginPage(url)) {
      // On the login page with a saved login: offer a fingerprint sign-in (once per screen).
      if (!_autoLoginTried && await Store.hasErpLogin(c.erpHost)) {
        _autoLoginTried = true;
        await _tryBiometricAutoLogin(ctrl);
      }
      return;
    }

    // Left the login page => the user is signed in. If they just typed a login, keep it in step
    // (password may have changed) when already enabled, or offer to turn fingerprint login on.
    final creds = _pendingCapture;
    if (creds != null) {
      _pendingCapture = null;
      if (await Store.hasErpLogin(c.erpHost)) {
        await Store.saveErpLogin(c.erpHost, creds['email']!, creds['password']!);
      } else {
        await _offerEnableBiometricLogin(creds);
      }
    }
  }

  Future<bool> _biometricsReady() async {
    try {
      final a = LocalAuthentication();
      return await a.isDeviceSupported() && await a.canCheckBiometrics;
    } catch (_) {
      return false;
    }
  }

  Future<void> _tryBiometricAutoLogin(InAppWebViewController ctrl) async {
    final creds = await Store.erpLogin(c.erpHost);
    if (creds == null) return;
    bool ok = false;
    try {
      ok = await LocalAuthentication().authenticate(
        localizedReason: 'Sign in to ${c.name}',
        persistAcrossBackgrounding: true,
      );
    } catch (_) {
      ok = false;
    }
    if (!ok) return;
    final js = '''
(function(){
  var forms = document.querySelectorAll('form'); var f = null;
  for (var i=0;i<forms.length;i++){ if (forms[i].querySelector('input[type=password]')) { f = forms[i]; break; } }
  if (!f) return;
  var e = f.querySelector('input[type=email]') || f.querySelector('input[name=email]') || f.querySelector('input[type=text]');
  var p = f.querySelector('input[type=password]');
  if (!e || !p) return;
  e.value = ${jsonEncode(creds['email'])}; p.value = ${jsonEncode(creds['password'])};
  e.dispatchEvent(new Event('input', {bubbles:true})); p.dispatchEvent(new Event('input', {bubbles:true}));
  if (f.requestSubmit) { f.requestSubmit(); } else { f.submit(); }
})();
''';
    await ctrl.evaluateJavascript(source: js);
  }

  Future<void> _offerEnableBiometricLogin(Map<String, String> creds) async {
    if (!await _biometricsReady()) return;
    if (!mounted) return;
    final enable = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Enable fingerprint login?'),
        content: Text(
            'Next time, sign in to ${c.name} with your fingerprint, face or screen lock instead of typing your password.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Not now')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: c.primary),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Enable'),
          ),
        ],
      ),
    );
    if (enable == true) {
      await Store.saveErpLogin(c.erpHost, creds['email']!, creds['password']!);
      if (mounted) {
        setState(() => _bioLogin = true);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Fingerprint login is on. You can turn it off in Settings.')),
        );
      }
    }
  }

  Future<void> _setBiometricLogin(bool on) async {
    if (on) {
      if (await Store.hasErpLogin(c.erpHost)) {
        if (mounted) setState(() => _bioLogin = true);
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Sign in to ${c.name} once — you\'ll then be asked to turn this on.')),
        );
      }
    } else {
      await Store.clearErpLogin(c.erpHost);
      if (mounted) setState(() => _bioLogin = false);
    }
  }

  Future<NavigationActionPolicy> _route(Uri uri) async {
    if (['about', 'data', 'javascript', 'blob'].contains(uri.scheme)) return NavigationActionPolicy.ALLOW;
    final web = uri.scheme == 'http' || uri.scheme == 'https';
    // Developers roam freely; staff stay inside their own company's ERP.
    if (web && (widget.roamAnyHost || c.owns(uri))) return NavigationActionPolicy.ALLOW;
    // Phone, email, WhatsApp, maps and other websites open outside the app.
    await launchUrl(uri, mode: LaunchMode.externalApplication).catchError((_) => false);
    return NavigationActionPolicy.CANCEL;
  }

  Future<void> _download(Uri url, String? suggested, String? mime) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(const SnackBar(content: Text('Downloading…'), duration: Duration(seconds: 2)));
    try {
      final cookies = await CookieManager.instance().getCookies(url: WebUri.uri(url));
      final ua = await _web?.evaluateJavascript(source: 'navigator.userAgent');
      final res = await http.get(url, headers: {
        'Cookie': cookies.map((k) => '${k.name}=${k.value}').join('; '),
        if (ua is String) 'User-Agent': ua,
      }).timeout(const Duration(minutes: 2));
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      var name = suggested;
      final cd = res.headers['content-disposition'];
      final m = cd == null ? null : RegExp(r'''filename\*?=(?:UTF-8'')?["']?([^"';]+)''').firstMatch(cd);
      name ??= m?.group(1);
      name ??= url.pathSegments.isNotEmpty && url.pathSegments.last.contains('.') ? url.pathSegments.last : 'download';
      name = Uri.decodeComponent(name).replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/$name');
      await file.writeAsBytes(res.bodyBytes);
      final r = await OpenFilex.open(file.path, type: mime);
      if (r.type != ResultType.done) {
        messenger.showSnackBar(SnackBar(content: Text('Saved $name, but no app on this phone can open it.')));
      }
    } catch (e) {
      messenger.showSnackBar(const SnackBar(content: Text('Download failed. Please try again.')));
    }
  }

  /// The server-defined settings items, or a built-in default so the sheet still
  /// works before the first /status (or against an older server).
  List<ShellMenuItem> _menuItems() {
    if (_menu.isNotEmpty) return _menu;
    return [
      ShellMenuItem(
        key: 'notifications',
        title: 'Notifications',
        subtitle: 'Choose which alerts you get on this phone',
        icon: 'notifications',
        link: 'notifications',
      ),
    ];
  }

  IconData _iconFor(String name) {
    switch (name) {
      case 'notifications':
        return Icons.notifications_none_rounded;
      case 'help':
        return Icons.help_outline_rounded;
      case 'info':
        return Icons.info_outline_rounded;
      case 'person':
        return Icons.person_outline_rounded;
      case 'document':
        return Icons.description_outlined;
      default:
        return Icons.open_in_new_rounded;
    }
  }

  /// Open a shell item: a fixed [url], or a server page resolved via /app-link.
  Future<void> _openShellItem(ShellMenuItem item) async {
    final messenger = ScaffoldMessenger.of(context);
    String? url = item.url;
    if (url == null && item.link != null) {
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const Center(child: CircularProgressIndicator()),
      );
      // When this phone can switch ERPs (multi-ERP user or developer) it isn't locked
      // to one company, so tell the server which ERP is open — otherwise a user-bound
      // page (e.g. notifications) would fall back to an arbitrary company. Locked users
      // ignore this.
      url = await Api.appLink(item.link!, companyId: widget.canSwitch ? c.id : null);
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop(); // close the spinner
    }
    if (!mounted) return;
    if (url == null) {
      messenger.showSnackBar(
        SnackBar(content: Text("Couldn't open ${item.title}. Please check your connection and try again.")),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => WebPageScreen(url: url!, title: item.title, company: c)),
    );
  }

  void _showInfo() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              CompanyLogo(name: c.name, url: c.logoUrl, size: 44, color: c.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(c.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  Text(c.erpHost, style: TextStyle(color: Colors.grey.shade600)),
                ]),
              ),
            ]),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('App lock'),
              subtitle: const Text('Ask for fingerprint, face or screen lock when you come back to the app'),
              value: widget.appLock,
              onChanged: (v) {
                Navigator.pop(ctx);
                widget.onAppLockChanged(v);
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Fingerprint login'),
              subtitle: Text('Sign in to ${c.name} with your fingerprint, face or screen lock'),
              value: _bioLogin,
              onChanged: (v) {
                Navigator.pop(ctx);
                _setBiometricLogin(v);
              },
            ),
            for (final item in _menuItems())
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(_iconFor(item.icon), color: c.primary),
                title: Text(item.title),
                subtitle: item.subtitle == null ? null : Text(item.subtitle!),
                trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                onTap: () {
                  Navigator.pop(ctx);
                  _openShellItem(item);
                },
              ),
            const SizedBox(height: 4),
            if (widget.roamAnyHost)
              Text('Developer mode — this phone is not locked. Use “Switch ERP” to open another company.',
                  style: TextStyle(color: Colors.grey.shade700, height: 1.4))
            else if (widget.canSwitch)
              Text('You have access to more than one ERP. Use “Switch ERP” to move between them.',
                  style: TextStyle(color: Colors.grey.shade700, height: 1.4))
            else
              Text('This phone is linked to ${c.name}. To use another company, ask your system administrator.',
                  style: TextStyle(color: Colors.grey.shade700, height: 1.4)),
            const SizedBox(height: 12),
            Text('${Brand.appName} · Developed by Amanuel Tilahun',
                style: TextStyle(color: Colors.grey.shade500, fontSize: 12)),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final onPrimary = c.primary.computeLuminance() > .5 ? Colors.black87 : Colors.white;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (_web != null && await _web!.canGoBack()) {
          _web!.goBack();
        } else {
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: c.primary,
          foregroundColor: onPrimary,
          titleSpacing: 12,
          title: Row(children: [
            CompanyLogo(name: c.name, url: c.logoUrl, size: 32, color: c.primary),
            const SizedBox(width: 10),
            Expanded(child: Text(c.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
          ]),
          actions: [
            if (widget.onSwitch != null)
              IconButton(tooltip: 'Switch ERP', icon: const Icon(Icons.swap_horiz), onPressed: widget.onSwitch),
            IconButton(
                tooltip: 'Home',
                icon: const Icon(Icons.home_outlined),
                onPressed: () => _web?.loadUrl(urlRequest: URLRequest(url: WebUri(c.loginUrl)))),
            IconButton(tooltip: 'Reload', icon: const Icon(Icons.refresh), onPressed: () => _web?.reload()),
            IconButton(tooltip: 'Settings', icon: const Icon(Icons.more_vert), onPressed: _showInfo),
          ],
          bottom: _progress > 0 && _progress < 1
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(3),
                  child: LinearProgressIndicator(value: _progress, minHeight: 3, color: Brand.gold, backgroundColor: Colors.transparent))
              : null,
        ),
        body: Stack(children: [
          InAppWebView(
            initialUrlRequest: URLRequest(url: WebUri(c.loginUrl)),
            pullToRefreshController: _refresh,
            initialSettings: InAppWebViewSettings(
              applicationNameForUserAgent: userAgentSuffix,
              useShouldOverrideUrlLoading: true,
              useOnDownloadStart: true,
              javaScriptCanOpenWindowsAutomatically: true,
              supportMultipleWindows: true,
              supportZoom: true,
              builtInZoomControls: true,
              displayZoomControls: false,
              mediaPlaybackRequiresUserGesture: false,
              allowsInlineMediaPlayback: true,
              thirdPartyCookiesEnabled: true,
              transparentBackground: false,
            ),
            onWebViewCreated: (ctrl) {
              _web = ctrl;
              // The login form reports the email + password the user typed, so the app can offer
              // to remember them for fingerprint sign-in. Nothing is stored until the user agrees.
              ctrl.addJavaScriptHandler(
                handlerName: 'erpLoginSubmit',
                callback: (args) {
                  if (args.length >= 2 && args[0] is String && args[1] is String) {
                    final email = (args[0] as String).trim();
                    final password = args[1] as String;
                    if (email.isNotEmpty && password.isNotEmpty) {
                      _pendingCapture = {'email': email, 'password': password};
                    }
                  }
                  return null;
                },
              );
            },
            shouldOverrideUrlLoading: (ctrl, action) async {
              final url = action.request.url;
              return url == null ? NavigationActionPolicy.ALLOW : _route(url);
            },
            onCreateWindow: (ctrl, action) async {
              final url = action.request.url;
              if (url != null && await _route(url) == NavigationActionPolicy.ALLOW) {
                ctrl.loadUrl(urlRequest: URLRequest(url: url));
              }
              return false;
            },
            onLoadStart: (_, _) => setState(() => _offline = null),
            onLoadStop: (ctrl, url) async {
              _refresh.endRefreshing();
              setState(() {
                _progress = 1;
                _firstLoadDone = true;
              });
              _onPush(); // apply a notification tap that arrived before the ERP was ready
              await _onPageReady(ctrl, url);
            },
            onProgressChanged: (_, p) {
              if (p == 100) _refresh.endRefreshing();
              setState(() => _progress = p / 100);
            },
            onReceivedError: (_, req, err) {
              _refresh.endRefreshing();
              if (req.isForMainFrame ?? true) setState(() => _offline = err.description);
            },
            onDownloadStartRequest: (_, req) => _download(req.url, req.suggestedFilename, req.mimeType),
            onPrintRequest: (_, _, _) async => false,
            onPermissionRequest: (_, req) async =>
                PermissionResponse(resources: req.resources, action: PermissionResponseAction.GRANT),
          ),
          if (!_firstLoadDone && _offline == null) Positioned.fill(child: Splash(company: c)),
          if (_offline != null)
            Positioned.fill(
              child: ColoredBox(
                color: Colors.white,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.wifi_off_rounded, size: 56, color: c.primary),
                      const SizedBox(height: 14),
                      const Text('Can\'t reach the ERP', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 8),
                      Text('Check your internet connection and try again.',
                          textAlign: TextAlign.center, style: TextStyle(color: Colors.grey.shade700)),
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: c.primary, foregroundColor: onPrimary),
                        onPressed: () {
                          setState(() => _offline = null);
                          _web?.reload();
                        },
                        icon: const Icon(Icons.refresh),
                        label: const Text('Try again'),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}
