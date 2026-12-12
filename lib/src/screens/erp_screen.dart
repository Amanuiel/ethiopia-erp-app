import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../brand.dart';
import '../models.dart';
import 'splash.dart';

const userAgentSuffix = 'EthiopiaERP/1.0';

/// The company's ERP inside the app, under a bar with the company's own name, logo and colour.
class ErpScreen extends StatefulWidget {
  const ErpScreen(
      {super.key,
      required this.company,
      required this.appLock,
      required this.onAppLockChanged,
      this.developer = false,
      this.onSwitch});
  final Company company;
  final bool appLock;
  final ValueChanged<bool> onAppLockChanged;

  /// Developer session: browse anywhere (not just this company's domain) and
  /// show a "Switch ERP" action that returns to the company picker.
  final bool developer;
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

  Company get c => widget.company;

  @override
  void initState() {
    super.initState();
    _refresh = PullToRefreshController(
      settings: PullToRefreshSettings(color: c.primary),
      onRefresh: () async => _web?.reload(),
    );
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

  Future<NavigationActionPolicy> _route(Uri uri) async {
    if (['about', 'data', 'javascript', 'blob'].contains(uri.scheme)) return NavigationActionPolicy.ALLOW;
    final web = uri.scheme == 'http' || uri.scheme == 'https';
    // Developers roam freely; staff stay inside their own company's ERP.
    if (web && (widget.developer || c.owns(uri))) return NavigationActionPolicy.ALLOW;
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
            const SizedBox(height: 4),
            if (widget.developer)
              Text('Developer mode — this phone is not locked. Use “Switch ERP” to open another company.',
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
            onWebViewCreated: (ctrl) => _web = ctrl,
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
            onLoadStop: (_, _) {
              _refresh.endRefreshing();
              setState(() {
                _progress = 1;
                _firstLoadDone = true;
              });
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
