import 'package:flutter/material.dart';

import '../brand.dart';

/// Full-screen notice: access turned off, phone blocked.
class MessageScreen extends StatelessWidget {
  const MessageScreen({super.key, required this.title, required this.message, required this.icon, this.action, this.onAction});
  final String title;
  final String message;
  final IconData icon;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Brand.navy,
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 56, color: Brand.gold),
                const SizedBox(height: 18),
                Text(title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                Text(message,
                    textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFC9D3DE), height: 1.4)),
                if (action != null) ...[
                  const SizedBox(height: 24),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white54)),
                    onPressed: onAction,
                    child: Text(action!),
                  ),
                ],
              ]),
            ),
          ),
        ),
      );
}
