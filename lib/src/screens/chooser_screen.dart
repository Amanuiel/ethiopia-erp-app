import 'package:flutter/material.dart';

import '../brand.dart';
import '../models.dart';

/// Pick which ERP to open. Shown to multi-ERP users and developers — no lock, so
/// you can come back here and switch any time. [subtitle] explains which it is.
class ChooserScreen extends StatelessWidget {
  const ChooserScreen(
      {super.key, required this.companies, required this.onPick, required this.onSignOut, required this.subtitle});
  final List<Company> companies;
  final void Function(Company) onPick;
  final VoidCallback onSignOut;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Brand.navy,
      body: SafeArea(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Image.asset('assets/icon/icon.png', width: 44, height: 44),
                const Spacer(),
                TextButton.icon(
                  onPressed: onSignOut,
                  icon: const Icon(Icons.logout, size: 18, color: Color(0xFFC9D3DE)),
                  label: const Text('Sign out', style: TextStyle(color: Color(0xFFC9D3DE))),
                ),
              ]),
              const SizedBox(height: 12),
              const Text('Choose an ERP',
                  style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              const TriBar(),
              const SizedBox(height: 10),
              Text(subtitle,
                  style: const TextStyle(color: Color(0xFFC9D3DE), fontSize: 14, height: 1.4)),
            ]),
          ),
          Expanded(
            child: companies.isEmpty
                ? const Center(
                    child: Text('No active ERPs yet.', style: TextStyle(color: Color(0xFF8FA0B3))))
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    itemCount: companies.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, i) {
                      final c = companies[i];
                      return Material(
                        color: Colors.white.withValues(alpha: .06),
                        borderRadius: BorderRadius.circular(14),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => onPick(c),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Row(children: [
                              CompanyLogo(name: c.name, url: c.logoUrl, size: 44, color: c.primary),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(c.name,
                                      style: const TextStyle(
                                          color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
                                  const SizedBox(height: 2),
                                  Text(c.erpHost,
                                      style: const TextStyle(color: Color(0xFF8FA0B3), fontSize: 13)),
                                ]),
                              ),
                              const Icon(Icons.chevron_right, color: Color(0xFF8FA0B3)),
                            ]),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ]),
      ),
    );
  }
}
