import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'src/agent/agent_service.dart';
import 'src/api.dart';
import 'src/brand.dart';
import 'src/models.dart';
import 'src/push.dart';
import 'src/screens/agent_consent_screen.dart';
import 'src/screens/chooser_screen.dart';
import 'src/screens/erp_screen.dart';
import 'src/screens/lock_screen.dart';
import 'src/screens/lookup_screen.dart';
import 'src/screens/message_screen.dart';
import 'src/screens/splash.dart';
import 'src/store.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  PushService.init(); // sets up Firebase messaging if the build carries its config; no-op otherwise
  runApp(const EthiopiaErpApp());
}

enum _Mode { loading, lookup, chooser, erp, disabled, blocked, agentConsent }

/// Decides what to show: sign-in, the company's ERP, or a notice from the administrator.
class EthiopiaErpApp extends StatefulWidget {
  const EthiopiaErpApp({super.key});
  @override
  State<EthiopiaErpApp> createState() => _EthiopiaErpAppState();
}

class _EthiopiaErpAppState extends State<EthiopiaErpApp> with WidgetsBindingObserver {
  _Mode _mode = _Mode.loading;
  Company? _company;
  AgentConfig? _agent; // field-agent tracking config for this company (if enrolled)
  bool _canSwitch = false; // multi-ERP user or developer: show the picker + "Switch ERP"
  bool _roamAnyHost = false; // developer only: WebView may leave this ERP's site
  List<Company> _companies = [];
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
    if (await Store.token() == null) {
      setState(() => _mode = _Mode.lookup);
      return;
    }

    // Signed in already: make sure this phone's push token is registered.
    unawaited(PushService.register());

    // A phone that can switch ERPs (developer, or a multi-ERP user): pick up the saved
    // ERP list and whichever company was open last.
    final isDev = await Store.isDeveloper();
    if (isDev || await Store.isRoam()) {
      _canSwitch = true;
      _roamAnyHost = isDev;
      _companies = await Store.companies();
      final last = await Store.company();
      setState(() {
        _company = last;
        _mode = last != null ? _Mode.erp : _Mode.chooser;
        _locked = _appLock && last != null;
      });
      await _check();
      return;
    }

    final saved = await Store.company();
    if (saved == null) {
      setState(() => _mode = _Mode.lookup);
      return;
    }
    if (mounted) setState(() => _company = saved); // brand the loader with the saved company while we check in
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
      case Active(:final company, :final agent):
        await Store.demoteToSingle(company);
        _agent = agent;
        final tracking = agent?.tracking ?? false;
        final needConsent = tracking && !await Store.agentConsented();
        if (!mounted) return;
        setState(() {
          // A single-ERP (or folded-back) session: no picker, site-locked.
          _canSwitch = false;
          _roamAnyHost = false;
          _companies = [];
          _company = company;
          _mode = needConsent ? _Mode.agentConsent : _Mode.erp;
        });
        if (tracking && !needConsent) {
          unawaited(AgentService.instance.start(agent!));
        } else if (!tracking) {
          unawaited(AgentService.instance.stop());
        }
      case Developer(:final companies):
        await Store.saveCompanies(companies);
        setState(() {
          _canSwitch = true;
          _roamAnyHost = true;
          _companies = companies;
          _notice = null;
          // Don't yank the user out of an ERP they're using; just refresh the list.
          if (_mode != _Mode.erp) _mode = _Mode.chooser;
        });
      case Roam(:final companies):
        await Store.promoteToRoam(companies);
        setState(() {
          _canSwitch = true;
          _roamAnyHost = false;
          _companies = companies;
          _notice = null;
          if (_mode != _Mode.erp) _mode = _Mode.chooser;
        });
      case SignedOut(:final message):
        await Store.clearSession();
        unawaited(PushService.clear());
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
      if ((_company != null || _canSwitch) && DateTime.now().difference(_lastCheck) > const Duration(minutes: 5)) _check();
    }
  }

  Future<void> _onResolved(ResolveResult r) async {
    switch (r) {
      case CompanyResult(:final company):
        await Store.saveSession(r.token, company);
        unawaited(PushService.register());
        setState(() {
          _canSwitch = false;
          _roamAnyHost = false;
          _companies = [];
          _company = company;
          _notice = null;
          _mode = _Mode.erp;
          _lastCheck = DateTime.now();
        });
      case DeveloperResult(:final companies):
        await Store.saveDeveloper(r.token, companies);
        unawaited(PushService.register());
        setState(() {
          _canSwitch = true;
          _roamAnyHost = true;
          _companies = companies;
          _company = null;
          _notice = null;
          _mode = _Mode.chooser;
          _lastCheck = DateTime.now();
        });
      case RoamResult(:final companies):
        await Store.saveRoam(r.token, companies);
        unawaited(PushService.register());
        setState(() {
          _canSwitch = true;
          _roamAnyHost = false;
          _companies = companies;
          _company = null;
          _notice = null;
          _mode = _Mode.chooser;
          _lastCheck = DateTime.now();
        });
    }
  }

  /// Developer opened one of the ERPs from the picker.
  Future<void> _openCompany(Company company) async {
    await Store.saveCompany(company); // brands the loader and reopens here next launch
    setState(() {
      _company = company;
      _mode = _Mode.erp;
      _locked = false;
    });
  }

  void _backToChooser() => setState(() => _mode = _Mode.chooser);

  Future<void> _signOut() async {
    await Store.clearSession();
    unawaited(PushService.clear());
    setState(() {
      _canSwitch = false;
      _roamAnyHost = false;
      _companies = [];
      _company = null;
      _notice = null;
      _mode = _Mode.lookup;
    });
  }

  Future<void> _setAppLock(bool on) async {
    await Store.setAppLock(on);
    setState(() => _appLock = on);
  }

  void _onAgentConsented() {
    final a = _agent;
    if (a != null) unawaited(AgentService.instance.start(a));
    setState(() => _mode = _Mode.erp);
  }

  @override
  Widget build(BuildContext context) {
    final c = _company;
    final primary = c?.primary ?? Brand.navy;

    final Widget home = switch (_mode) {
      _Mode.loading => Splash(company: _company),
      _Mode.agentConsent => AgentConsentScreen(
          company: c!,
          config: _agent ?? AgentConfig.off(),
          onAccepted: _onAgentConsented),
      _Mode.lookup => LookupScreen(onResult: _onResolved, notice: _notice),
      _Mode.chooser => ChooserScreen(
          companies: _companies,
          onPick: _openCompany,
          onSignOut: _signOut,
          subtitle: _roamAnyHost
              ? 'Developer mode — open any company and browse freely. You can switch back here any time.'
              : 'Choose an ERP to open. You can switch between your ERPs here any time.'),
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
          : ErpScreen(
              company: c!,
              appLock: _appLock,
              onAppLockChanged: _setAppLock,
              canSwitch: _canSwitch,
              roamAnyHost: _roamAnyHost,
              onSwitch: _canSwitch ? _backToChooser : null),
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
