import 'package:flutter/material.dart';

import '../api.dart';
import '../brand.dart';
import '../models.dart';

/// First screen: the user types their work email or phone and we find their company's ERP.
class LookupScreen extends StatefulWidget {
  const LookupScreen({super.key, required this.onSignedIn, this.notice});
  final void Function(String token, Company company) onSignedIn;
  final String? notice;

  @override
  State<LookupScreen> createState() => _LookupScreenState();
}

class _LookupScreenState extends State<LookupScreen> {
  final _ctrl = TextEditingController();
  bool _busy = false;
  String? _error;
  Company? _lockedTo;

  Future<void> _submit() async {
    final v = _ctrl.text.trim();
    if (v.isEmpty) {
      setState(() => _error = 'Enter your work email or phone number.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _lockedTo = null;
    });
    try {
      final (token, company) = await Api.resolve(v);
      if (!mounted) return;
      widget.onSignedIn(token, company);
    } on ApiException catch (e) {
      setState(() {
        _error = e.message;
        _lockedTo = e.lockedCompany;
      });
    } catch (_) {
      setState(() => _error = 'No connection. Check your internet and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Brand.navy,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Image.asset('assets/icon/icon.png', width: 64, height: 64),
                const SizedBox(height: 20),
                const Text(Brand.appName,
                    style: TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                const TriBar(),
                const SizedBox(height: 16),
                const Text('Sign in to your company ERP. Use the email or phone number registered in your ERP account.',
                    style: TextStyle(color: Color(0xFFC9D3DE), fontSize: 15, height: 1.4)),
                const SizedBox(height: 28),
                if (widget.notice != null && widget.notice!.isNotEmpty) ...[
                  _Banner(text: widget.notice!, color: Brand.gold),
                  const SizedBox(height: 16),
                ],
                TextField(
                  controller: _ctrl,
                  enabled: !_busy,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  textInputAction: TextInputAction.go,
                  onSubmitted: (_) => _submit(),
                  decoration: const InputDecoration(
                    hintText: 'Work email or phone (09…)',
                    floatingLabelBehavior: FloatingLabelBehavior.never,
                    prefixIcon: Icon(Icons.badge_outlined),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  _Banner(text: _error!, color: const Color(0xFFFFB4AB)),
                ],
                if (_lockedTo != null) ...[
                  const SizedBox(height: 12),
                  Row(children: [
                    CompanyLogo(name: _lockedTo!.name, url: _lockedTo!.logoUrl, size: 32),
                    const SizedBox(width: 10),
                    Expanded(
                        child: Text('This phone is linked to ${_lockedTo!.name}.',
                            style: const TextStyle(color: Colors.white))),
                  ]),
                ],
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: Brand.gold,
                        foregroundColor: Brand.navy,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                    onPressed: _busy ? null : _submit,
                    child: _busy
                        ? const SizedBox(
                            width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Brand.navy))
                        : const Text('Continue', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  ),
                ),
                const SizedBox(height: 28),
                const Text('Not found? Ask your company\'s ERP administrator to add you.',
                    style: TextStyle(color: Color(0xFF8FA0B3), fontSize: 13)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text, required this.color});
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .14),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: .5)),
        ),
        child: Text(text, style: TextStyle(color: color, height: 1.35)),
      );
}
