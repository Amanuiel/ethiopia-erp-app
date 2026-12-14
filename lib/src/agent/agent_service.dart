import 'dart:async';
import 'dart:io';

import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:geolocator/geolocator.dart';

import '../api.dart';
import '../models.dart';

/// Runs the Play-safe agent collectors (location, device, presence) when the
/// company is enrolled and the agent has consented. Android only — the feature
/// is off on iOS. A persistent "location sharing active" notification keeps the
/// agent aware while it runs (transparency) and keeps the OS from killing it.
class AgentService {
  AgentService._();
  static final AgentService instance = AgentService._();

  bool _running = false;
  StreamSubscription<Position>? _posSub;
  Timer? _pingTimer;
  final List<Map<String, dynamic>> _buffer = [];
  int? _lastBattery;

  /// Start (or re-sync) collection for this config. No-op unless Android,
  /// tracking is on, and location permission is granted.
  Future<void> start(AgentConfig cfg) async {
    if (!Platform.isAndroid || !cfg.tracking) {
      await stop();
      return;
    }
    if (_running) return;
    if (!await _hasLocationPermission()) return;

    _running = true;

    if (cfg.collects('location')) {
      final settings = AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 20,
        intervalDuration: Duration(seconds: cfg.locationInterval),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'Location sharing active',
          notificationText: 'Your work location is shared with your employer while you use the app.',
          enableWakeLock: true,
        ),
      );
      _posSub = Geolocator.getPositionStream(locationSettings: settings).listen(_onPosition, onError: (_) {});
    }

    // Presence + device heartbeat.
    await _ping();
    _pingTimer = Timer.periodic(Duration(seconds: cfg.pingInterval), (_) => _ping());
  }

  Future<void> stop() async {
    _running = false;
    await _posSub?.cancel();
    _posSub = null;
    _pingTimer?.cancel();
    _pingTimer = null;
    _buffer.clear();
  }

  /// Ask for location permission, escalating to "always" for background use.
  Future<bool> requestPermission() async {
    if (!Platform.isAndroid) return false;
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) {
      p = await Geolocator.requestPermission();
    }
    if (p == LocationPermission.deniedForever) {
      await Geolocator.openAppSettings();
      p = await Geolocator.checkPermission();
    }
    // Escalate to "Allow all the time" (background) when the OS allows a second prompt.
    if (p == LocationPermission.whileInUse) {
      p = await Geolocator.requestPermission();
    }
    return p == LocationPermission.always || p == LocationPermission.whileInUse;
  }

  Future<bool> _hasLocationPermission() async {
    final p = await Geolocator.checkPermission();
    return p == LocationPermission.always || p == LocationPermission.whileInUse;
  }

  void _onPosition(Position p) {
    _buffer.add({
      'latitude': p.latitude,
      'longitude': p.longitude,
      'accuracy': p.accuracy,
      'speed': p.speed,
      'heading': p.heading,
      'altitude': p.altitude,
      'battery': _lastBattery,
      'is_moving': p.speed > 1.0,
      'recorded_at': p.timestamp.toUtc().toIso8601String(),
    });
    if (_buffer.length >= 5) {
      _flush();
    }
  }

  Future<void> _flush() async {
    if (_buffer.isEmpty) return;
    final batch = List<Map<String, dynamic>>.from(_buffer);
    final ok = await Api.agentLocations(batch);
    if (ok) {
      _buffer.removeRange(0, batch.length.clamp(0, _buffer.length));
    } else if (_buffer.length > 500) {
      _buffer.removeRange(0, _buffer.length - 500); // cap on repeated failure
    }
  }

  Future<void> _ping() async {
    try {
      _lastBattery = await Battery().batteryLevel;
      final charging = (await Battery().batteryState) == BatteryState.charging;
      final conn = await Connectivity().checkConnectivity();
      String net = 'offline';
      if (conn.contains(ConnectivityResult.wifi)) {
        net = 'wifi';
      } else if (conn.contains(ConnectivityResult.mobile)) {
        net = 'mobile';
      }
      String os = 'android';
      try {
        final a = await DeviceInfoPlugin().androidInfo;
        os = 'Android ${a.version.release}';
      } catch (_) {}

      await Api.agentPing({
        'battery': _lastBattery,
        'charging': charging,
        'network': net,
        'os_version': os,
        'recorded_at': DateTime.now().toUtc().toIso8601String(),
      });
      await _flush(); // piggyback a location flush
    } catch (_) {}
  }
}
