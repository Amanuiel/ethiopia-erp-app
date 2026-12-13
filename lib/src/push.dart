import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;

import 'api.dart';
import 'store.dart';

/// Background/terminated messages wake a separate isolate. For a notification
/// payload the OS draws the tray entry itself, so there's nothing to do here —
/// but a handler must be registered or firebase_messaging drops the message.
@pragma('vm:entry-point')
Future<void> _backgroundHandler(RemoteMessage message) async {}

/// Push notifications for the ERP app, through Firebase Cloud Messaging.
///
/// Dormant unless the build carries Firebase config (google-services.json /
/// GoogleService-Info.plist): [init] simply returns and everything else no-ops,
/// so the app runs identically with or without push wired up.
class PushService {
  PushService._();

  /// A URL a notification wants opened. ErpScreen watches this and loads it in
  /// the WebView when it belongs to the ERP the user is in.
  static final ValueNotifier<String?> pendingUrl = ValueNotifier<String?>(null);

  static bool _ready = false;
  static final FlutterLocalNotificationsPlugin _local = FlutterLocalNotificationsPlugin();
  static const AndroidNotificationChannel _channel = AndroidNotificationChannel(
    'erp_default',
    'ERP notifications',
    description: 'Approvals and alerts from your ERP',
    importance: Importance.high,
  );

  static Future<void> init() async {
    if (_ready) return;
    try {
      await Firebase.initializeApp();
    } catch (_) {
      // No Firebase config in this build: push stays off, app works as before.
      return;
    }
    _ready = true;

    FirebaseMessaging.onBackgroundMessage(_backgroundHandler);

    await _local.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (resp) {
        final payload = resp.payload;
        if (payload != null && payload.isNotEmpty) pendingUrl.value = payload;
      },
    );
    await _local
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(_channel);

    // Show banners while the app is in the foreground on iOS too.
    await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      sound: true,
    );

    FirebaseMessaging.onMessage.listen(_showForeground);
    FirebaseMessaging.onMessageOpenedApp.listen(_route);
    final initial = await FirebaseMessaging.instance.getInitialMessage();
    if (initial != null) _route(initial);

    FirebaseMessaging.instance.onTokenRefresh.listen(_sendToken);
  }

  /// Ask for notification permission (iOS prompt, Android 13+) and register the
  /// device's FCM token with erp-admin. Call after the user is signed in.
  static Future<void> register() async {
    if (!_ready) return;
    try {
      await FirebaseMessaging.instance.requestPermission();
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null) await _sendToken(token);
    } catch (_) {}
  }

  /// On sign-out: drop the token so this phone stops receiving the ERP's pushes.
  static Future<void> clear() async {
    pendingUrl.value = null;
    if (!_ready) return;
    try {
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {}
  }

  static Future<void> _sendToken(String token) async {
    final deviceToken = await Store.token();
    if (deviceToken == null) return;
    try {
      await http
          .post(
            Uri.parse('$apiBase/push-token'),
            headers: {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $deviceToken',
            },
            body: jsonEncode({'push_token': token}),
          )
          .timeout(const Duration(seconds: 15));
    } catch (_) {
      // Best-effort; onTokenRefresh / next launch will try again.
    }
  }

  static void _showForeground(RemoteMessage message) {
    final n = message.notification;
    if (n == null) return;
    _local.show(
      n.hashCode,
      n.title,
      n.body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          _channel.id,
          _channel.name,
          channelDescription: _channel.description,
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: const DarwinNotificationDetails(),
      ),
      payload: message.data['url'] as String?,
    );
  }

  static void _route(RemoteMessage message) {
    final url = message.data['url'];
    if (url is String && url.isNotEmpty) pendingUrl.value = url;
  }
}
