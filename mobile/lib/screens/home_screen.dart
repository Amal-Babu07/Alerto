import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:android_intent_plus/android_intent.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:geolocator/geolocator.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import '../app_config.dart';
import '../background/emergency_notifier.dart';
import '../theme.dart';
import '../voice_config.dart';
import '../widgets/custom_button.dart';
import '../widgets/custom_text_field.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const String _pendingVictimPopupAlertIdKey =
      'pending_victim_popup_alert_id';

  static const double _foregroundShakeDeltaThreshold = 7.2;
  static const int _foregroundShakeStreakRequired = 4;
  static const int _foregroundShakeCooldownSec = 45;
  static const int _voiceTriggerCooldownSec = 45;

  final _formKey = GlobalKey<FormState>();
  final stt.SpeechToText _speech = stt.SpeechToText();

  final TextEditingController _serverUrlController = TextEditingController();
  final TextEditingController _dnsHostController = TextEditingController();
  final TextEditingController _aesKeyController = TextEditingController();
  final TextEditingController _cancelPinController = TextEditingController();

  bool _loading = true;
  bool _saving = false;
  bool _monitoringEnabled = false;
  bool _checkingServer = false;
  bool? _serverHealthy;
  bool _locationGranted = false;
  bool _backgroundLocationGranted = false;
  bool _micGranted = false;
  bool _notificationGranted = false;
  bool _activityGranted = false;
  bool _alarmPopupOpen = false;
  String _status = 'Loading...';
  String _serverStatusText = 'Server not checked';
  StreamSubscription<AccelerometerEvent>? _accSub;
  Timer? _victimPollTimer;
  Timer? _vibrationTimer;
  int _shakeStreak = 0;
  DateTime? _lastShakeSosAt;
  DateTime? _lastVoiceSosAt;
  DateTime? _lastVoiceRestartAt;
  bool _sendingShakeSos = false;
  bool _voiceAvailable = false;
  bool _voiceListening = false;
  String _triggerPhrase = VoiceDefaults.triggerPhrase;
  String _cancelPhrase = VoiceDefaults.cancelPhrase;
  String? _activeVictimAlertId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final cfg = await AppConfig.load(prefs);
    await _refreshPermissionStatus();
    if (!mounted) return;
    setState(() {
      _serverUrlController.text = cfg.serverUrl;
      _dnsHostController.text = cfg.dnsHost;
      _aesKeyController.text = cfg.aesKeyB64;
      _cancelPinController.text =
          prefs.getString('victim_cancel_pin') ?? '1234';
      _triggerPhrase =
          prefs.getString(VoiceConfigKeys.triggerPhrase) ??
          VoiceDefaults.triggerPhrase;
      _cancelPhrase =
          prefs.getString(VoiceConfigKeys.cancelPhrase) ??
          VoiceDefaults.cancelPhrase;
      _monitoringEnabled = cfg.monitoringEnabled;
      _loading = false;
      _status = cfg.monitoringEnabled
          ? 'Monitoring enabled'
          : 'Monitoring disabled';
    });
    if (cfg.monitoringEnabled) {
      await _ensureBackgroundServiceRunning();
      _startForegroundShakeMonitor();
      await _startVoiceMonitor();
    }
    _startVictimPingPoller();
    await _showPendingVictimPopupIfAny();
  }

  Future<void> _showPendingVictimPopupIfAny() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final id = prefs.getString(_pendingVictimPopupAlertIdKey);
      if (id == null || id.isEmpty) return;
      if (!mounted || _alarmPopupOpen) return;
      _activeVictimAlertId = id;
      _showVictimAlarmPopup(id);
    } catch (_) {
      // Keep startup resilient.
    }
  }

  Future<void> _clearPendingVictimPopupFlag() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_pendingVictimPopupAlertIdKey);
      await prefs.remove('pending_victim_popup_at');
    } catch (_) {
      // Ignore local persistence failures.
    }
  }

  Future<void> _ensureBackgroundServiceRunning() async {
    try {
      final service = FlutterBackgroundService();
      final running = await service.isRunning();
      if (!running) {
        await service.startService();
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _status = 'Background service start failed';
      });
    }
  }

  Future<void> _stopBackgroundService() async {
    try {
      FlutterBackgroundService().invoke('stop_service');
    } catch (_) {
      // Keep UI responsive even if service channel is unavailable.
    }
  }

  Future<void> _refreshPermissionStatus() async {
    final location = await Permission.locationWhenInUse.status;
    final backgroundLocation = await Permission.locationAlways.status;
    final microphone = await Permission.microphone.status;
    final notification = await Permission.notification.status;
    final activity = await Permission.activityRecognition.status;
    if (!mounted) return;
    setState(() {
      _locationGranted = location.isGranted;
      _backgroundLocationGranted = backgroundLocation.isGranted;
      _micGranted = microphone.isGranted;
      _notificationGranted = notification.isGranted;
      _activityGranted = activity.isGranted;
    });
  }

  @override
  void dispose() {
    _stopForegroundShakeMonitor();
    _stopVoiceMonitor();
    _stopVictimPingPoller();
    _cancelPinController.dispose();
    _serverUrlController.dispose();
    _dnsHostController.dispose();
    _aesKeyController.dispose();
    super.dispose();
  }

  Future<void> _saveConfig() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await AppConfig.save(
        prefs,
        serverUrl: _serverUrlController.text.trim(),
        dnsHost: _dnsHostController.text.trim(),
        aesKeyB64: _aesKeyController.text.trim(),
      );
      await prefs.setString(
        'victim_cancel_pin',
        _cancelPinController.text.trim().isEmpty
            ? '1234'
            : _cancelPinController.text.trim(),
      );
      FlutterBackgroundService().invoke('update_config');
      if (!mounted) return;
      setState(() => _status = 'Saved configuration');
      await _checkServerHealth();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Configuration saved'),
            backgroundColor: AppTheme.successGreen,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _setMonitoring(bool enabled) async {
    try {
      if (enabled) {
        final mic = await Permission.microphone.request();
        final loc = await Permission.locationWhenInUse.request();
        final locAlways = await Permission.locationAlways.request();
        final act = await Permission.activityRecognition.request();
        final notif = await Permission.notification.request();
        if (!notif.isGranted ||
            !mic.isGranted ||
            !loc.isGranted ||
            !locAlways.isGranted ||
            !act.isGranted) {
          if (!mounted) return;
          setState(() {
            _monitoringEnabled = false;
            _status =
                'Permissions required (mic, location always, activity, notification)';
          });
          return;
        }

        await _ensureBackgroundServiceRunning();
        _startForegroundShakeMonitor();
        await _startVoiceMonitor();
      } else {
        _stopForegroundShakeMonitor();
        _stopVoiceMonitor();
        await _stopBackgroundService();
      }

      final prefs = await SharedPreferences.getInstance();
      await AppConfig.setMonitoringEnabled(prefs, enabled);
      if (!mounted) return;
      setState(() {
        _monitoringEnabled = enabled;
        _status = enabled
            ? 'Monitoring enabled (foreground + background)'
            : 'Monitoring disabled';
      });
      await _refreshPermissionStatus();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _monitoringEnabled = false;
        _status = 'Monitoring switch failed: $e';
      });
    }
  }

  Future<void> _requestLocationIfNeeded() async {
    final perm = await Permission.locationWhenInUse.status;
    if (perm.isGranted) return;
    await Permission.locationWhenInUse.request();
    await _refreshPermissionStatus();
  }

  Future<void> _sendManualSos() async {
    await _requestLocationIfNeeded();
    await _sendDevAlert(source: 'manual');
    if (!mounted) return;
    setState(() => _status = 'Manual SOS requested');
  }

  void _startForegroundShakeMonitor() {
    _accSub?.cancel();
    _accSub = accelerometerEventStream().listen((e) async {
      if (!_monitoringEnabled || _sendingShakeSos) return;
      final mag = sqrt((e.x * e.x) + (e.y * e.y) + (e.z * e.z));
      final delta = (mag - 9.80665).abs();

      // Strong shake detection with stricter threshold and streak.
      if (delta > _foregroundShakeDeltaThreshold) {
        _shakeStreak += 1;
      } else {
        _shakeStreak = max(0, _shakeStreak - 1);
      }

      final now = DateTime.now();
      if (_shakeStreak >= _foregroundShakeStreakRequired &&
          (_lastShakeSosAt == null ||
              now.difference(_lastShakeSosAt!).inSeconds >=
                  _foregroundShakeCooldownSec)) {
        _shakeStreak = 0;
        _lastShakeSosAt = now;
        _sendingShakeSos = true;
        try {
          await _sendDevAlert(source: 'motion_shake_foreground');
          if (!mounted) return;
          setState(() => _status = 'Shake detected. SOS sent.');
        } finally {
          _sendingShakeSos = false;
        }
      }
    });
  }

  void _stopForegroundShakeMonitor() {
    _accSub?.cancel();
    _accSub = null;
    _shakeStreak = 0;
  }

  Future<void> _startVoiceMonitor() async {
    if (!_monitoringEnabled) return;
    try {
      if (!_voiceAvailable) {
        _voiceAvailable = await _speech.initialize(
          onStatus: _onVoiceStatus,
          onError: (err) {
            _voiceListening = false;
            if (!mounted) return;
            if (_isBenignVoiceTimeout(err.errorMsg)) {
              final now = DateTime.now();
              if (_monitoringEnabled &&
                  (_lastVoiceRestartAt == null ||
                      now.difference(_lastVoiceRestartAt!).inSeconds >= 1)) {
                _lastVoiceRestartAt = now;
                unawaited(_startVoiceMonitor());
              }
              return;
            }
          },
          debugLogging: false,
        );
      }
      if (!_voiceAvailable) {
        return;
      }
      if (_voiceListening) return;
      await _speech.listen(
        onResult: (result) {
          final words = result.recognizedWords.trim();
          if (words.isNotEmpty) {
            _handleVoiceTranscript(words);
          }
        },
        listenOptions: stt.SpeechListenOptions(
          partialResults: true,
          listenMode: stt.ListenMode.dictation,
          cancelOnError: false,
        ),
        listenFor: const Duration(seconds: 45),
        pauseFor: const Duration(seconds: 3),
      );
      _voiceListening = true;
    } catch (_) {
      _voiceListening = false;
    }
  }

  void _stopVoiceMonitor() {
    try {
      _speech.stop();
    } catch (_) {}
    _voiceListening = false;
  }

  void _onVoiceStatus(String status) {
    final listening = status.toLowerCase().contains('listening');
    _voiceListening = listening;
    if (!_monitoringEnabled) return;
    if (listening) return;
    final now = DateTime.now();
    if (_lastVoiceRestartAt != null &&
        now.difference(_lastVoiceRestartAt!).inSeconds < 2) {
      return;
    }
    _lastVoiceRestartAt = now;
    unawaited(_startVoiceMonitor());
  }

  void _handleVoiceTranscript(String text) {
    final heard = _normalizeSpeechText(text);
    final trigger = _normalizeSpeechText(_triggerPhrase);
    final cancel = _normalizeSpeechText(_cancelPhrase);

    if (_matchesPhrase(heard, cancel)) {
      if (!mounted) return;
      setState(() => _status = 'Cancel phrase heard. Canceling SOS...');
      unawaited(_cancelLatestSosForSelf());
      return;
    }

    if (!_matchesPhrase(heard, trigger)) return;
    final now = DateTime.now();
    if (_lastVoiceSosAt != null &&
        now.difference(_lastVoiceSosAt!).inSeconds < _voiceTriggerCooldownSec) {
      return;
    }
    _lastVoiceSosAt = now;
    unawaited(_sendVoiceTriggeredSos());
  }

  Future<void> _sendVoiceTriggeredSos() async {
    if (_sendingShakeSos) return;
    _sendingShakeSos = true;
    try {
      await _sendDevAlert(source: 'voice_user_phrase');
      if (!mounted) return;
      setState(() => _status = 'Voice trigger detected. SOS sent.');
    } catch (_) {
      if (!mounted) return;
      setState(() => _status = 'Voice trigger failed to send SOS');
    } finally {
      _sendingShakeSos = false;
    }
  }

  Future<void> _cancelLatestSosForSelf() async {
    try {
      final serverRaw = _serverUrlController.text.trim();
      final src = Uri.tryParse(serverRaw);
      if (src == null || src.host.isEmpty) return;

      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getString('user_id');
      final deviceId = prefs.getString('device_id');
      if (userId == null && deviceId == null) return;

      final listUri = Uri(
        scheme: src.scheme,
        host: src.host,
        port: src.hasPort ? src.port : null,
        path: '/api/alerts',
      );

      final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
      final req = await client.getUrl(listUri);
      final res = await req.close();
      if (res.statusCode != 200) return;
      final body = await res.transform(utf8.decoder).join();
      final jsonMap = jsonDecode(body) as Map<String, dynamic>;
      final rows = (jsonMap['alerts'] as List<dynamic>? ?? const []);

      Map<String, dynamic>? target;
      for (final raw in rows) {
        if (raw is! Map) continue;
        final a = raw.cast<String, dynamic>();
        final sameVictim =
            (userId != null && a['userId'] == userId) ||
            (deviceId != null && a['deviceId'] == deviceId);
        if (!sameVictim) continue;
        if (a['resolved'] == true) continue;
        target = a;
        break;
      }
      if (target == null) return;
      final id = (target['id'] ?? '').toString();
      if (id.isEmpty) return;

      final cancelUri = Uri(
        scheme: src.scheme,
        host: src.host,
        port: src.hasPort ? src.port : null,
        path: '/api/alerts/$id/victim-cancel',
      );
      final cancelReq = await client.postUrl(cancelUri);
      await cancelReq.close();

      if (mounted) {
        setState(() => _status = 'SOS cancelled by voice command');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _status = 'Voice cancel failed');
      }
    }
  }

  String _normalizeSpeechText(String input) {
    return input
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  bool _matchesPhrase(String heard, String phrase) {
    if (heard.isEmpty || phrase.isEmpty) return false;
    if (heard.contains(phrase)) return true;

    final phraseTokens = phrase
        .split(' ')
        .where((t) => t.trim().isNotEmpty)
        .toList();
    if (phraseTokens.isEmpty) return false;

    // Accept when every phrase token appears in heard text.
    return phraseTokens.every((token) => heard.contains(token));
  }

  bool _isBenignVoiceTimeout(String message) {
    final m = message.toLowerCase();
    return m.contains('speech_timeout') ||
        m.contains('error_speech_timeout') ||
        m.contains('no match') ||
        m.contains('no_match') ||
        m.contains('no speech');
  }

  void _startVictimPingPoller() {
    _victimPollTimer?.cancel();
    _victimPollTimer = Timer.periodic(const Duration(seconds: 4), (_) async {
      if (_alarmPopupOpen) return;
      await _checkVictimPing();
    });
  }

  void _stopVictimPingPoller() {
    _victimPollTimer?.cancel();
    _victimPollTimer = null;
    _vibrationTimer?.cancel();
    _vibrationTimer = null;
  }

  Future<void> _sendDevAlert({required String source}) async {
    final serverRaw = _serverUrlController.text.trim();
    final src = Uri.tryParse(serverRaw);
    if (src == null || src.host.isEmpty) return;
    final uri = Uri(
      scheme: src.scheme,
      host: src.host,
      port: src.hasPort ? src.port : null,
      path: '/api/dev-alert',
    );

    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getString('user_id') ?? 'demo-user';
    final deviceId = prefs.getString('device_id') ?? 'demo-device';
    final phone = prefs.getString('victim_phone');

    final location = await _getAccurateLocation();

    final payload = {
      'userId': userId,
      'deviceId': deviceId,
      'phone': phone,
      'source': source,
      'ts': DateTime.now().toUtc().toIso8601String(),
      'location': location,
      'scores': {'motion': 0.8, 'voice': 0.0, 'fusion': 0.8},
    };

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    final req = await client.postUrl(uri);
    req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
    req.write(jsonEncode(payload));
    final res = await req.close();
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('SOS send failed (${res.statusCode})');
    }
  }

  Future<void> _checkVictimPing() async {
    try {
      final serverRaw = _serverUrlController.text.trim();
      final src = Uri.tryParse(serverRaw);
      if (src == null || src.host.isEmpty) return;
      final uri = Uri(
        scheme: src.scheme,
        host: src.host,
        port: src.hasPort ? src.port : null,
        path: '/api/alerts',
      );

      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getString('user_id');
      final deviceId = prefs.getString('device_id');
      if (userId == null && deviceId == null) return;

      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 6);
      final req = await client.getUrl(uri);
      final res = await req.close();
      if (res.statusCode != 200) return;
      final body = await res.transform(utf8.decoder).join();
      final jsonMap = jsonDecode(body) as Map<String, dynamic>;
      final rows = (jsonMap['alerts'] as List<dynamic>? ?? const []);

      Map<String, dynamic>? target;
      for (final raw in rows) {
        if (raw is! Map) continue;
        final a = raw.cast<String, dynamic>();
        final sameVictim =
            (userId != null && a['userId'] == userId) ||
            (deviceId != null && a['deviceId'] == deviceId);
        if (!sameVictim) continue;
        if (a['resolved'] == true) continue;
        if (a['victimPingState'] == 'cancelled_by_victim') continue;
        if (a['victimPingRequestedAt'] != null) {
          target = a;
          break;
        }
      }
      if (target == null) return;
      final id = (target['id'] ?? '').toString();
      if (id.isEmpty || _activeVictimAlertId == id) return;
      _activeVictimAlertId = id;
      await _ackVictimPing(id);
      if (!mounted) return;
      _showVictimAlarmPopup(id);
    } catch (_) {
      // Keep polling resilient.
    }
  }

  Future<void> _ackVictimPing(String alertId) async {
    final src = Uri.tryParse(_serverUrlController.text.trim());
    if (src == null || src.host.isEmpty) return;
    final uri = Uri(
      scheme: src.scheme,
      host: src.host,
      port: src.hasPort ? src.port : null,
      path: '/api/alerts/$alertId/victim-ack',
    );
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    final req = await client.postUrl(uri);
    await req.close();
  }

  Future<void> _cancelVictimAlert(String alertId) async {
    final src = Uri.tryParse(_serverUrlController.text.trim());
    if (src == null || src.host.isEmpty) return;
    final uri = Uri(
      scheme: src.scheme,
      host: src.host,
      port: src.hasPort ? src.port : null,
      path: '/api/alerts/$alertId/victim-cancel',
    );
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    final req = await client.postUrl(uri);
    await req.close();
  }

  void _showVictimAlarmPopup(String alertId) {
    _alarmPopupOpen = true;
    unawaited(EmergencyNotifier.cancelVictimCheck(alertId));
    _vibrationTimer?.cancel();
    _vibrationTimer = Timer.periodic(const Duration(milliseconds: 900), (_) {
      HapticFeedback.heavyImpact();
    });

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return AlertDialog(
          backgroundColor: const Color(0xFF1C222F),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Row(
            children: const [
              Icon(Icons.crisis_alert, color: Color(0xFFFF5A5A)),
              SizedBox(width: 8),
              Text('Emergency Verification'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const Text(
                'No cancel within 2 minutes means emergency continues.',
                style: TextStyle(color: Color(0xFFFFC7C7), fontSize: 12.5),
              ),
              const SizedBox(height: 18),
              InkWell(
                borderRadius: BorderRadius.circular(90),
                onTap: () async {
                  await _promptCancelPinAndCancel(alertId);
                },
                child: Container(
                  width: 150,
                  height: 150,
                  decoration: const BoxDecoration(
                    color: Color(0x2AFFFFFF),
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: Container(
                      width: 96,
                      height: 96,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: const Color(0xFFD7DBE3),
                          width: 2,
                        ),
                      ),
                      child: const Center(
                        child: Text(
                          'Cancel',
                          style: TextStyle(
                            color: Colors.black87,
                            fontWeight: FontWeight.w600,
                            fontSize: 16,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () {
                  Navigator.of(context).pop();
                  _alarmPopupOpen = false;
                  _activeVictimAlertId = null;
                  _vibrationTimer?.cancel();
                  _vibrationTimer = null;
                  unawaited(_clearPendingVictimPopupFlag());
                },
                child: const Text(
                  'I need help',
                  style: TextStyle(color: Colors.white70),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _promptCancelPinAndCancel(String alertId) async {
    final pinController = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('Enter Safety PIN'),
          content: TextField(
            controller: pinController,
            keyboardType: TextInputType.number,
            obscureText: true,
            decoration: const InputDecoration(
              hintText: 'PIN',
              prefixIcon: Icon(Icons.lock_outline),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Back'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Confirm'),
            ),
          ],
        );
      },
    );
    if (ok != true || !mounted) return;

    final expected = _cancelPinController.text.trim().isEmpty
        ? '1234'
        : _cancelPinController.text.trim();
    if (pinController.text.trim() != expected) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Wrong PIN')));
      return;
    }

    await _cancelVictimAlert(alertId);
    await _clearPendingVictimPopupFlag();
    if (!mounted) return;
    Navigator.of(context).pop();
    _alarmPopupOpen = false;
    _activeVictimAlertId = null;
    _vibrationTimer?.cancel();
    _vibrationTimer = null;
    setState(() => _status = 'SOS cancelled with PIN');
  }

  Future<Map<String, dynamic>?> _getAccurateLocation() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return null;

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return null;
      }

      try {
        final pos = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.bestForNavigation,
          timeLimit: const Duration(seconds: 8),
        );
        return {'lat': pos.latitude, 'lon': pos.longitude, 'acc': pos.accuracy};
      } catch (_) {
        final last = await Geolocator.getLastKnownPosition();
        if (last == null) return null;
        return {
          'lat': last.latitude,
          'lon': last.longitude,
          'acc': last.accuracy,
        };
      }
    } catch (_) {
      return null;
    }
  }

  Future<void> _openBatteryOptimizationSettings() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final intent = AndroidIntent(
        action: 'android.settings.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS',
        data: 'package:${info.packageName}',
      );
      await intent.launch();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open battery settings')),
      );
    }
  }

  String? _validateServerUrl(String? v) {
    final s = (v ?? '').trim();
    if (s.isEmpty) return 'Required';
    final uri = Uri.tryParse(s);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      return 'Enter a valid URL';
    }
    if (!s.startsWith('http://') && !s.startsWith('https://')) {
      return 'Must start with http:// or https://';
    }
    if (uri.host == 'localhost' || uri.host == '127.0.0.1') {
      return 'Use your PC LAN IP, not localhost';
    }
    return null;
  }

  String? _validateAesKey(String? v) {
    final s = (v ?? '').trim();
    if (s.isEmpty) return 'Required';
    try {
      final bytes = base64Decode(s);
      if (bytes.length != 32) return 'Key must decode to 32 bytes';
      return null;
    } catch (_) {
      return 'Invalid base64 key';
    }
  }

  Future<void> _checkServerHealth() async {
    final rawUrl = _serverUrlController.text.trim();
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || uri.host.isEmpty || !uri.hasScheme) {
      if (!mounted) return;
      setState(() {
        _serverHealthy = false;
        _serverStatusText = 'Invalid server URL';
      });
      return;
    }

    final healthUri = Uri(
      scheme: uri.scheme,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: '/health',
    );

    setState(() => _checkingServer = true);
    try {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 5);
      final req = await client.getUrl(healthUri);
      req.headers.set('Accept', 'application/json');
      final res = await req.close();
      if (!mounted) return;
      setState(() {
        _serverHealthy = res.statusCode == 200;
        _serverStatusText = _serverHealthy == true
            ? 'Server reachable'
            : 'Server error: ${res.statusCode}';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _serverHealthy = false;
        _serverStatusText = 'Server not reachable';
      });
    } finally {
      if (mounted) setState(() => _checkingServer = false);
    }
  }

  Future<void> _requestCriticalPermissions() async {
    await Permission.microphone.request();
    await Permission.locationWhenInUse.request();
    await Permission.locationAlways.request();
    await Permission.notification.request();
    await Permission.activityRecognition.request();
    await _refreshPermissionStatus();
  }

  Widget _statusBadge({required String label, required bool value}) {
    final color = value ? AppTheme.successGreen : AppTheme.warningRed;
    final bg = value
        ? AppTheme.successGreen.withValues(alpha: 0.18)
        : AppTheme.warningRed.withValues(alpha: 0.18);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.45), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            value ? Icons.check_circle : Icons.cancel,
            size: 14,
            color: color,
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: AppTheme.bodySmall.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Alerto'),
        actions: [
          IconButton(
            icon: const Icon(Icons.info_outline),
            onPressed: () => Navigator.of(context).pushNamed('/status'),
          ),
        ],
      ),
      body: Container(
        decoration: const BoxDecoration(gradient: AppTheme.backgroundGradient),
        child: SafeArea(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(AppTheme.spacingL),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(AppTheme.spacingM),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF10243D), Color(0xFF152A46)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(
                              AppTheme.radiusL,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('System Status', style: AppTheme.heading3),
                              const SizedBox(height: AppTheme.spacingS),
                              Text(
                                _status,
                                style: AppTheme.bodyMedium.copyWith(
                                  color: Colors.white.withValues(alpha: 0.8),
                                ),
                              ),
                              const SizedBox(height: AppTheme.spacingM),
                              Row(
                                children: [
                                  _statusBadge(
                                    label: _monitoringEnabled
                                        ? 'Monitoring ON'
                                        : 'Monitoring OFF',
                                    value: _monitoringEnabled,
                                  ),
                                  const SizedBox(width: AppTheme.spacingS),
                                  _statusBadge(
                                    label: _serverStatusText,
                                    value: _serverHealthy ?? false,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: AppTheme.spacingL),
                        Container(
                          padding: const EdgeInsets.all(AppTheme.spacingM),
                          decoration: BoxDecoration(
                            color: AppTheme.cardBackground.withValues(
                              alpha: 0.7,
                            ),
                            borderRadius: BorderRadius.circular(
                              AppTheme.radiusL,
                            ),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.06),
                              width: 1,
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Monitoring',
                                      style: AppTheme.bodyLarge.copyWith(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: AppTheme.spacingXS),
                                    Text(
                                      _monitoringEnabled
                                          ? 'Running in background'
                                          : 'Paused',
                                      style: AppTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              Switch(
                                value: _monitoringEnabled,
                                onChanged: (v) => _setMonitoring(v),
                                activeThumbColor: AppTheme.primaryBlue,
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: AppTheme.spacingXL),
                        Text('Server Configuration', style: AppTheme.heading2),
                        const SizedBox(height: AppTheme.spacingM),

                        CustomTextField(
                          label: 'Server URL',
                          hint: 'http://192.168.x.x:8443/api/sos',
                          icon: Icons.link,
                          controller: _serverUrlController,
                          validator: _validateServerUrl,
                        ),
                        const SizedBox(height: AppTheme.spacingL),
                        CustomTextField(
                          label: 'DNS Host (optional)',
                          hint: 'server-ip (UDP fallback)',
                          icon: Icons.dns,
                          controller: _dnsHostController,
                        ),
                        const SizedBox(height: AppTheme.spacingL),
                        CustomTextField(
                          label: 'AES-256 Key (base64)',
                          hint: '32-byte key, base64 encoded',
                          icon: Icons.key,
                          controller: _aesKeyController,
                          validator: _validateAesKey,
                        ),
                        const SizedBox(height: AppTheme.spacingL),
                        CustomTextField(
                          label: 'Cancel PIN (victim)',
                          hint: 'Enter 4-8 digit safety PIN',
                          icon: Icons.password,
                          controller: _cancelPinController,
                          isPassword: true,
                          keyboardType: TextInputType.number,
                          validator: (v) {
                            final s = (v ?? '').trim();
                            if (s.isEmpty) return 'Required';
                            if (s.length < 4 || s.length > 8) {
                              return 'Use 4 to 8 digits';
                            }
                            if (!RegExp(r'^[0-9]+$').hasMatch(s)) {
                              return 'Digits only';
                            }
                            return null;
                          },
                        ),

                        const SizedBox(height: AppTheme.spacingL),
                        CustomButton(
                          text: 'Save Configuration',
                          onPressed: _saveConfig,
                          isLoading: _saving,
                          icon: Icons.save,
                        ),
                        const SizedBox(height: AppTheme.spacingS),
                        CustomButton(
                          text: _checkingServer
                              ? 'Checking Server...'
                              : 'Test Server Connection',
                          onPressed: _checkServerHealth,
                          isLoading: _checkingServer,
                          isOutlined: true,
                          icon: Icons.cloud_done,
                        ),

                        const SizedBox(height: AppTheme.spacingXL),
                        Text('Voice', style: AppTheme.heading2),
                        const SizedBox(height: AppTheme.spacingM),
                        CustomButton(
                          text: 'Voice Command Settings',
                          onPressed: () => Navigator.of(
                            context,
                          ).pushNamed('/voice-commands'),
                          isOutlined: true,
                          icon: Icons.mic,
                        ),

                        const SizedBox(height: AppTheme.spacingXL),
                        Text('Permissions', style: AppTheme.heading2),
                        const SizedBox(height: AppTheme.spacingM),
                        Wrap(
                          spacing: AppTheme.spacingS,
                          runSpacing: AppTheme.spacingS,
                          children: [
                            _statusBadge(
                              label: 'Location',
                              value: _locationGranted,
                            ),
                            _statusBadge(
                              label: 'Location Always',
                              value: _backgroundLocationGranted,
                            ),
                            _statusBadge(
                              label: 'Microphone',
                              value: _micGranted,
                            ),
                            _statusBadge(
                              label: 'Notifications',
                              value: _notificationGranted,
                            ),
                            _statusBadge(
                              label: 'Activity',
                              value: _activityGranted,
                            ),
                          ],
                        ),
                        const SizedBox(height: AppTheme.spacingS),
                        CustomButton(
                          text: 'Request All Permissions',
                          onPressed: _requestCriticalPermissions,
                          isOutlined: true,
                          icon: Icons.verified_user,
                        ),

                        const SizedBox(height: AppTheme.spacingXL),
                        Text('Testing', style: AppTheme.heading2),
                        const SizedBox(height: AppTheme.spacingM),
                        CustomButton(
                          text: 'Send SOS Now',
                          onPressed: _sendManualSos,
                          icon: Icons.warning_amber_rounded,
                        ),

                        const SizedBox(height: AppTheme.spacingXL),
                        if (Theme.of(context).platform ==
                            TargetPlatform.android)
                          CustomButton(
                            text: 'Battery Optimization Settings',
                            onPressed: () async {
                              await _openBatteryOptimizationSettings();
                            },
                            isOutlined: true,
                            icon: Icons.battery_full,
                          ),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}
