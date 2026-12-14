import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../agent/agent_service.dart';
import '../api.dart';
import '../models.dart';
import '../store.dart';

/// Mandatory, plain-language consent the agent must accept before using the app
/// (shown only when the company is enrolled). Lists exactly what is collected —
/// here the Play-safe set: location + device/status. Declining closes the app.
class AgentConsentScreen extends StatefulWidget {
  const AgentConsentScreen({super.key, required this.company, required this.config, required this.onAccepted});

  final Company company;
  final AgentConfig config;
  final VoidCallback onAccepted;

  @override
  State<AgentConsentScreen> createState() => _AgentConsentScreenState();
}

class _AgentConsentScreenState extends State<AgentConsentScreen> {
  bool _agree = false;
  bool _busy = false;
  String? _error;

  Color get _c => widget.company.primary;

  Future<void> _accept() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    // The agent must actually grant location for tracking to work.
    final granted = await AgentService.instance.requestPermission();
    if (!granted) {
      setState(() {
        _busy = false;
        _error = 'Please allow location access to continue. The app needs it to share your work location.';
      });
      return;
    }
    await Api.agentConsent(widget.config.collect.isEmpty ? ['location', 'device', 'presence'] : widget.config.collect);
    await Store.setAgentConsented(true);
    if (!mounted) return;
    widget.onAccepted();
  }

  void _decline() => SystemNavigator.pop();

  Widget _card(IconData icon, String title, String body) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE5E7EB))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(color: _c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, color: _c, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
              const SizedBox(height: 2),
              Text(body, style: TextStyle(color: Colors.grey.shade600, fontSize: 12.5, height: 1.4)),
            ]),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false, // can't dismiss; must accept or exit
      child: Scaffold(
        backgroundColor: const Color(0xFFF6F7F9),
        body: SafeArea(
          child: Column(children: [
            Container(
              width: double.infinity,
              color: _c,
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${widget.company.name} · Agent',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14)),
                const SizedBox(height: 12),
                const Text('Before you start', style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text('${widget.company.name} uses this app to coordinate field work on your company phone. To do that, it shares the data below with your employer.',
                    style: const TextStyle(color: Colors.white, fontSize: 13.5, height: 1.5)),
              ]),
            ),
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(18, 16, 18, 8), children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 12, left: 2, right: 2),
                  child: Text('Nothing is collected until you accept.', style: TextStyle(color: Colors.grey.shade600, fontSize: 13)),
                ),
                _card(Icons.location_on_outlined, 'Location (all the time)',
                    'Your location while you work — including in the background — so your team can route, assign and support you. Please choose "Allow all the time" when asked.'),
                _card(Icons.phone_android_outlined, 'Device & status',
                    'Battery, network and when the app is online — so your status shows correctly.'),
                const SizedBox(height: 4),
                InkWell(
                  onTap: () => setState(() => _agree = !_agree),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE5E7EB))),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      SizedBox(
                        width: 24,
                        height: 24,
                        child: Checkbox(value: _agree, activeColor: _c, onChanged: (v) => setState(() => _agree = v ?? false)),
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text('I understand this is my company work phone, and I agree to share the data above with my employer while I use this app.',
                            style: TextStyle(fontSize: 13, height: 1.45)),
                      ),
                    ]),
                  ),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(_error!, style: const TextStyle(color: Color(0xFFB42318), fontSize: 12.5, height: 1.4)),
                  ),
              ]),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
              decoration: const BoxDecoration(color: Color(0xFFF6F7F9), border: Border(top: BorderSide(color: Color(0xFFE5E7EB)))),
              child: Column(children: [
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: _c,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                    ),
                    onPressed: (_agree && !_busy) ? _accept : null,
                    child: _busy
                        ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Text('Accept & Continue', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
                  ),
                ),
                TextButton(onPressed: _busy ? null : _decline, child: Text('Decline & exit', style: TextStyle(color: Colors.grey.shade600))),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
