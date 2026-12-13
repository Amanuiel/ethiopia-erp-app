import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../models.dart';

/// Opens the user's notification-preferences page (served by the central
/// server at a short-lived signed URL) in its own WebView, so it stays apart
/// from the ERP WebView and its domain rules. The page saves itself.
class NotificationSettingsScreen extends StatelessWidget {
  const NotificationSettingsScreen({super.key, required this.url, required this.company});

  final String url;
  final Company company;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: company.primary,
        foregroundColor: Colors.white,
        title: const Text('Notifications'),
      ),
      body: InAppWebView(
        initialUrlRequest: URLRequest(url: WebUri(url)),
        initialSettings: InAppWebViewSettings(
          transparentBackground: false,
          supportZoom: false,
        ),
      ),
    );
  }
}
