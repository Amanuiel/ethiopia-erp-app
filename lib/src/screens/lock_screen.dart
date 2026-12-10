import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';

import '../brand.dart';
import '../models.dart';

/// Shown over the ERP when the app lock is on and the app comes back after a while.
class LockScreen extends StatefulWidget {
  const LockScreen({super.key, required this.company, required this.onUnlocked});
  final Company company;
  final VoidCallback onUnlocked;

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
  }

  Future<void> _unlock() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final ok = await LocalAuthentication().authenticate(
        localizedReason: 'Unlock ${widget.company.name} ERP',
        persistAcrossBackgrounding: true,
      );
      if (ok) {
        widget.onUnlocked();
        return;
      }
      setState(() => _error = 'Not unlocked. Try again.');
    } catch (e) {
      setState(() => _error = 'Could not use fingerprint / face / screen lock on this phone.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.company;
    return Scaffold(
      backgroundColor: c.secondary,
      body: SafeArea(
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            CompanyLogo(name: c.name, url: c.logoUrl, size: 80, color: c.primary),
            const SizedBox(height: 16),
            Text(c.name, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700)),
            const SizedBox(height: 28),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: c.primary, padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14)),
              onPressed: _busy ? null : _unlock,
              icon: const Icon(Icons.fingerprint),
              label: const Text('Unlock'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: Colors.white70)),
            ],
          ]),
        ),
      ),
    );
  }
}
