import 'package:flutter/material.dart';

/// Ethiopia ERP's own look, used before a company is known.
class Brand {
  static const navy = Color(0xFF12263A);
  static const gold = Color(0xFFF5B700);
  static const green = Color(0xFF078930);
  static const red = Color(0xFFDA121A);
  static const appName = 'Ethiopia ERP';
}

ThemeData themeFor(Color primary) => ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: primary, primary: primary),
      scaffoldBackgroundColor: const Color(0xFFF6F7F9),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
        filled: true,
        fillColor: Colors.white,
      ),
    );

/// Company logo, or its first letter when there is no logo or it fails to load.
class CompanyLogo extends StatelessWidget {
  const CompanyLogo({super.key, required this.name, this.url, this.size = 36, this.color = Brand.navy});
  final String name;
  final String? url;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final letter = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(size * .22)),
      child: Text(name.isEmpty ? '?' : name[0].toUpperCase(),
          style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: size * .5)),
    );
    if (url == null) return letter;
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * .22),
      child: Container(
        color: Colors.white,
        width: size,
        height: size,
        padding: EdgeInsets.all(size * .08),
        child: Image.network(url!, fit: BoxFit.contain, errorBuilder: (_, _, _) => letter),
      ),
    );
  }
}

/// The three-colour bar under the Ethiopia ERP name.
class TriBar extends StatelessWidget {
  const TriBar({super.key, this.width = 72});
  final double width;
  @override
  Widget build(BuildContext context) => SizedBox(
        width: width,
        height: 5,
        child: const Row(children: [
          Expanded(child: ColoredBox(color: Brand.green)),
          Expanded(child: ColoredBox(color: Brand.gold)),
          Expanded(child: ColoredBox(color: Brand.red)),
        ]),
      );
}
