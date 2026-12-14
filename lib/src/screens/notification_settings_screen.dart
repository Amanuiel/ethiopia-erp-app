import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../models.dart';

/// Opens a server page (e.g. notification preferences) in its own WebView, apart
/// from the ERP WebView and its domain rules. Used for every config-driven shell
/// item, so new in-app pages need no app release — only a server menu entry.
class WebPageScreen extends StatelessWidget {
  const WebPageScreen({super.key, required this.url, required this.title, required this.company});

  final String url;
  final String title;
  final Company company;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: company.primary,
        foregroundColor: Colors.white,
        title: Text(title),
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
