import 'package:flutter/material.dart';

import '../brand.dart';
import '../models.dart';

/// Full-screen branded loader. Shows the company's own logo, name and colour while
/// something loads (app start, or the ERP page's first load). Falls back to the
/// Ethiopia ERP mark when no company is known yet.
class Splash extends StatelessWidget {
  const Splash({super.key, this.company});
  final Company? company;

  @override
  Widget build(BuildContext context) {
    final c = company;
    final bg = c?.secondary ?? Brand.navy;
    final accent = c?.primary ?? Brand.gold;
    final onBg = bg.computeLuminance() > .5 ? Colors.black87 : Colors.white;

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (c != null) ...[
                CompanyLogo(name: c.name, url: c.logoUrl, size: 104, color: c.primary),
                const SizedBox(height: 18),
                Text(c.name,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: onBg, fontSize: 20, fontWeight: FontWeight.w700)),
              ] else ...[
                Text(Brand.appName,
                    style: TextStyle(color: onBg, fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: .5)),
                const SizedBox(height: 10),
                const TriBar(width: 96),
              ],
              const SizedBox(height: 30),
              SizedBox(
                width: 26,
                height: 26,
                child: CircularProgressIndicator(strokeWidth: 2.6, color: accent),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
