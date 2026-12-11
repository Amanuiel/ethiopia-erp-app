import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'src/api.dart';
import 'src/brand.dart';
import 'src/models.dart';
import 'src/screens/erp_screen.dart';
import 'src/screens/lock_screen.dart';
import 'src/screens/lookup_screen.dart';
import 'src/screens/message_screen.dart';
import 'src/screens/splash.dart';
import 'src/store.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const EthiopiaErpApp());
}

enum _Mode { loading, lookup, erp, disabled, blocked }

/// Decides what to show: sign-in, the company's ERP, or a notice from the administrator.
class EthiopiaErpApp extends StatefulWidget {
  const EthiopiaErpApp({super.key});
  @override
  State<EthiopiaErpApp> createState() => _EthiopiaErpAppState();
}

class _EthiopiaErpAppState extends State<EthiopiaErpApp> with WidgetsBindingObserver {
  _Mode _mode = _Mode.loading;
  Company? _company;
  String? _notice;
  bool _appLock = false;
  bool _locked = false;
  DateTime? _pausedAt;
  DateTime _lastCheck = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _start() async {
    _appLock = await Store.appLock();
    final saved = await Store.company();
    if (saved != null && mounted) {
      setState(() => _company = saved); // brand the loader with the saved company while we check in
    }
    if (saved == null || await Store.token() == null) {
      setState(() => _mode = _Mode.lookup);
      return;
    }
    // Open the saved company right away; the server check below corrects it if an admin changed something.
    setState(() {
      _company = saved;
      _mode = _Mode.erp;
      _locked = _appLock;
    });
    await _check();
  }

  Future<void> _check() async {
    _lastCheck = DateTime.now();
    final s = await Api.status();
    if (!mounted) return;
    switch (s) {
      case Active(:final company):
        await Store.saveCompany(company);
        setState(() {
          _company = company;
          _mode = _Mode.erp;
        });
      case SignedOut(:final message):
        await Store.clearSession();
        setState(() {
          _company = null;
          _notice = message.isEmpty ? null : 'Your administrator changed your access. $message';
          _mode = _Mode.lookup;
        });
      case Disabled(:final message):
        setState(() {
          _notice = message;
          _mode = _Mode.disabled;
        });
      case Blocked(:final message):
        setState(() {
          _notice = message;
          _mode = _Mode.blocked;
        });
      case Offline():
        break; // keep the saved company; the ERP screen shows its own offline page
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _pausedAt = DateTime.now();
    if (state == AppLifecycleState.resumed) {
      final away = _pausedAt == null ? Duration.zero : DateTime.now().difference(_pausedAt!);
      if (_appLock && _mode == _Mode.erp && away > const Duration(minutes: 1)) setState(() => _locked = true);
      if (_company != null && DateTime.now().difference(_lastCheck) > const Duration(minutes: 5)) _check();
    }
  }

  Future<void> _signedIn(String token, Company company) async {
    await Store.saveSession(token, company);
    setState(() {
      _company = company;
      _notice = null;
      _mode = _Mode.erp;
      _lastCheck = DateTime.now();
    });
  }

  Future<void> _setAppLock(bool on) async {
    await Store.setAppLock(on);
    setState(() => _appLock = on);
  }

  @override
  Widget build(BuildContext context) {
    final c = _company;
    final primary = c?.primary ?? Brand.navy;

    final Widget home = switch (_mode) {
      _Mode.loading => Splash(company: _company),
      _Mode.lookup => LookupScreen(onSignedIn: _signedIn, notice: _notice),
      _Mode.disabled => MessageScreen(
          icon: Icons.block,
          title: 'Access turned off',
          message: _notice ?? 'Contact your system administrator.',
          action: 'Check again',
          onAction: _check),
      _Mode.blocked => MessageScreen(
          icon: Icons.phonelink_lock,
          title: 'This phone is blocked',
          message: _notice ?? 'Contact your system administrator.',
          action: 'Check again',
          onAction: _check),
      _Mode.erp => _locked
          ? LockScreen(company: c!, onUnlocked: () => setState(() => _locked = false))
          : ErpScreen(company: c!, appLock: _appLock, onAppLockChanged: _setAppLock),
    };

    return MaterialApp(
      title: c?.name ?? Brand.appName,
      debugShowCheckedModeBanner: false,
      theme: themeFor(primary),
      // Light status-bar icons on our dark screens; dark ones only on a light company colour.
      home: AnnotatedRegion<SystemUiOverlayStyle>(
        value: (_mode == _Mode.erp && !_locked && primary.computeLuminance() > .5)
            ? SystemUiOverlayStyle.dark
            : SystemUiOverlayStyle.light,
        child: home,
      ),
    );
  }
}
