import 'dart:ui';
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:io';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../app_config.dart';
import 'crypto_tx.dart';
import 'motion.dart';
import 'voice.dart';
import 'fusion.dart';

const String kServerHttpsUrl = String.fromEnvironment(
  'ALERTO_SERVER_URL',
  defaultValue: 'https://YOUR_SERVER/api/sos',
);
const String kDnsServerHost = String.fromEnvironment(
  'ALERTO_DNS_HOST',
  defaultValue: 'YOUR_SERVER_IP',
);
const int kDnsServerPort = 53;
const String kAesKeyB64 = String.fromEnvironment(
  'ALERTO_AES256_KEY_B64',
  defaultValue: '',
);
const String kDeviceIdPrefKey = 'device_id';
const String kUserIdPrefKey = 'user_id';
final Random _secureRandom = Random.secure();
const String kPendingQueuePrefKey = 'pending_sos_queue';
const String kVictimPhonePrefKey = 'victim_phone';
const int kMaxQueueLength = 50;
const bool kEnableVoiceEngine = false;
const double kFusionMotionWeight = 0.75;
const double kFusionVoiceWeight = 0.25;
const double kFusionTriggerThreshold = 0.78;
const double kMotionOnlyTriggerThreshold = 0.62;
const int kMotionConsecutiveRequired = 6;
const Duration kMinSosInterval = Duration(seconds: 60);
const Duration kSosConfirmationWindow = Duration(seconds: 12);
const Duration kVictimPingPollInterval = Duration(seconds: 4);
const String kLastVictimPingAlertIdKey = 'last_victim_ping_alert_id';
const String kLastVictimPingAtKey = 'last_victim_ping_requested_at';
const String kPendingVictimPopupAlertIdKey = 'pending_victim_popup_alert_id';
const String kPendingVictimPopupAtKey = 'pending_victim_popup_at';

@pragma('vm:entry-point')
void alertServiceOnStart(ServiceInstance service) {
  DartPluginRegistrant.ensureInitialized();
  unawaited(_alertServiceOnStart(service));
}

Future<void> _alertServiceOnStart(ServiceInstance service) async {
  // Move listener to the top so UI can get status even if init is slow
  service.on('get_status').listen((event) {
    service.invoke('status', {'message': 'Running. Monitoring sensors...'});
  });

  final prefs = await SharedPreferences.getInstance();
  final deviceId =
      prefs.getString(kDeviceIdPrefKey) ??
      _genAndStoreId(prefs, kDeviceIdPrefKey);
  final userId =
      prefs.getString(kUserIdPrefKey) ?? _genAndStoreId(prefs, kUserIdPrefKey);

  Future<AppConfig> loadCfg() => AppConfig.load(prefs);
  var cfg = await loadCfg();

  final motion = MotionMonitor();
  final voice = VoiceMonitor();
  final fusion = FusionEngine(
    motionWeight: kFusionMotionWeight,
    voiceWeight: kFusionVoiceWeight,
    threshold: kFusionTriggerThreshold,
    cooldown: const Duration(seconds: 45),
  );
  CryptoTx buildTx(AppConfig c) {
    final server = c.serverUrl.isNotEmpty ? c.serverUrl : kServerHttpsUrl;
    final host = c.dnsHost.isNotEmpty ? c.dnsHost : kDnsServerHost;
    final key = c.aesKeyB64.isNotEmpty ? c.aesKeyB64 : kAesKeyB64;
    return CryptoTx(
      serverHttpsUrl: server,
      dnsServerHost: host,
      dnsServerPort: kDnsServerPort,
      aesKeyB64: key,
    );
  }

  Future<void> enqueue(Map<String, dynamic> payload) async {
    final raw = prefs.getString(kPendingQueuePrefKey);
    final List<dynamic> list = raw == null ? [] : (json.decode(raw) as List);
    list.add(payload);
    while (list.length > kMaxQueueLength) {
      list.removeAt(0);
    }
    await prefs.setString(kPendingQueuePrefKey, json.encode(list));
  }

  Future<List<Map<String, dynamic>>> loadQueue() async {
    final raw = prefs.getString(kPendingQueuePrefKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = json.decode(raw) as List<dynamic>;
      return decoded
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveQueue(List<Map<String, dynamic>> queue) async {
    await prefs.setString(kPendingQueuePrefKey, json.encode(queue));
  }

  Future<void> flushQueue() async {
    final queue = await loadQueue();
    if (queue.isEmpty) return;
    final tx = buildTx(cfg);
    final result = await Connectivity().checkConnectivity();
    final preferHttps = !result.contains(ConnectivityResult.none);

    final remaining = <Map<String, dynamic>>[];
    for (final item in queue) {
      final ok = await tx.sendEncrypted(item, preferHttps: preferHttps);
      if (!ok) remaining.add(item);
    }
    await saveQueue(remaining);
  }

  Future<Map<String, dynamic>> makePayload({
    required String source,
    double? motionScore,
    double? voiceScore,
    double? fusionScore,
  }) async {
    final pos = await _safePosition();
    final victimPhone = prefs.getString(kVictimPhonePrefKey)?.trim();
    return {
      'userId': userId,
      'deviceId': deviceId,
      'ts': DateTime.now().toUtc().toIso8601String(),
      'source': source,
      'phone': victimPhone,
      'location': pos == null
          ? null
          : {'lat': pos.latitude, 'lon': pos.longitude, 'acc': pos.accuracy},
      'scores': {
        'motion': motionScore,
        'voice': voiceScore,
        'fusion': fusionScore,
      },
      'rand': _randHex(12),
      'ver': 1,
    };
  }

  Future<void> sendOrQueue(Map<String, dynamic> payload) async {
    final tx = buildTx(cfg);
    final result = await Connectivity().checkConnectivity();
    final ok = await tx.sendEncrypted(
      payload,
      preferHttps: !result.contains(ConnectivityResult.none),
    );
    if (ok) {
      service.invoke('status', {'message': 'SOS sent'});
      return;
    }

    final fallbackOk = await _sendDevFallback(cfg.serverUrl, payload);
    if (fallbackOk) {
      service.invoke('status', {'message': 'SOS sent (fallback mode)'});
      return;
    }

    await enqueue(payload);
    service.invoke('status', {'message': 'Queued SOS (no connectivity/key)'});
  }

  await motion.start();
  if (kEnableVoiceEngine) {
    await voice.start();
  }
  Map<String, dynamic>? pendingSos;
  DateTime? pendingSince;
  DateTime? lastSosSentAt;
  var motionHotStreak = 0;
  DateTime lastHeartbeat = DateTime.now();
  DateTime lastVictimPingPollAt = DateTime.fromMillisecondsSinceEpoch(0);

  service.on('update_config').listen((event) async {
    cfg = await loadCfg();
    service.invoke('status', {'message': 'Config updated'});
    await flushQueue();
  });

  service.on('trigger_sos').listen((event) async {
    cfg = await loadCfg();
    final source = (event?['source'] as String?) ?? 'manual';
    final payload = await makePayload(source: source);
    await sendOrQueue(payload);
  });

  Timer? loop;
  loop = Timer.periodic(const Duration(milliseconds: 600), (timer) async {
    try {
      cfg = await loadCfg();
      if (!cfg.monitoringEnabled) {
        await flushQueue();
        return;
      }

      if (DateTime.now().difference(lastVictimPingPollAt) >=
          kVictimPingPollInterval) {
        lastVictimPingPollAt = DateTime.now();
        await _pollVictimPingAndNotify(
          service: service,
          cfg: cfg,
          prefs: prefs,
          userId: userId,
          deviceId: deviceId,
        );
      }

      final command = kEnableVoiceEngine ? voice.consumeAndResetHit() : null;
      if (command == VoiceCommandType.cancel) {
        if (pendingSos != null) {
          pendingSos = null;
          pendingSince = null;
          service.invoke('status', {
            'message': 'SOS canceled by secret command',
          });
        } else {
          await _cancelLatestSosForSelf(cfg, userId, deviceId, service);
        }
        return;
      }

      if (command == VoiceCommandType.sos && pendingSos == null) {
        pendingSos = await makePayload(
          source: 'voice_secret',
          motionScore: motion.currentScore,
          voiceScore: 1.0,
          fusionScore: 1.0,
        );
        pendingSince = DateTime.now();
        service.invoke('status', {
          'message':
              'SOS pending. Say cancel phrase within ${kSosConfirmationWindow.inSeconds}s',
        });
      }

      final motionScore = motion.currentScore;
      final voiceScore = command == VoiceCommandType.sos ? 1.0 : 0.0;

      // Allow medium shake to trigger even without voice keyword.
      if (motionScore >= kMotionOnlyTriggerThreshold) {
        motionHotStreak += 1;
      } else {
        motionHotStreak = 0;
      }

      final canSendNow =
          lastSosSentAt == null ||
          DateTime.now().difference(lastSosSentAt!) >= kMinSosInterval;

      if (motionHotStreak >= kMotionConsecutiveRequired &&
          pendingSos == null &&
          canSendNow) {
        final payload = await makePayload(
          source: 'motion_shake_instant',
          motionScore: motionScore,
          voiceScore: voiceScore,
          fusionScore: motionScore,
        );
        motionHotStreak = 0;
        await sendOrQueue(payload);
        lastSosSentAt = DateTime.now();
        await flushQueue();
        service.invoke('status', {
          'message':
              'Motion shake detected (score ${motionScore.toStringAsFixed(2)}). SOS sent',
        });
      }

      final decision = fusion.update(motionScore, voiceScore);
      if (decision.triggered && pendingSos == null) {
        pendingSos = await makePayload(
          source: 'auto',
          motionScore: motionScore,
          voiceScore: voiceScore,
          fusionScore: decision.score,
        );
        pendingSince = DateTime.now();
        service.invoke('status', {
          'message':
              'SOS pending. Say cancel phrase within ${kSosConfirmationWindow.inSeconds}s',
        });
      }

      if (pendingSos != null && pendingSince != null) {
        final elapsed = DateTime.now().difference(pendingSince!);
        if (elapsed >= kSosConfirmationWindow) {
          if (canSendNow) {
            await sendOrQueue(pendingSos!);
            lastSosSentAt = DateTime.now();
            await flushQueue();
          }
          pendingSos = null;
          pendingSince = null;
        }
      }

      if (DateTime.now().difference(lastHeartbeat).inSeconds >= 3) {
        lastHeartbeat = DateTime.now();
        service.invoke('status', {
          'message':
              'Monitoring active | motion ${motionScore.toStringAsFixed(2)}',
        });
      }
    } catch (_) {
      // Keep service alive even if a sensor read / network send fails.
    }
  });

  service.on('stop_service').listen((event) {
    loop?.cancel();
    motion.dispose();
    if (kEnableVoiceEngine) {
      voice.dispose();
    }
    service.stopSelf();
  });
}

Future<bool> _sendDevFallback(
  String serverUrl,
  Map<String, dynamic> payload,
) async {
  try {
    if (serverUrl.isEmpty) return false;
    final src = Uri.parse(serverUrl);
    final uri = Uri(
      scheme: src.scheme,
      host: src.host,
      port: src.hasPort ? src.port : null,
      path: '/api/dev-alert',
    );

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    final req = await client.postUrl(uri);
    req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
    req.write(jsonEncode(payload));
    final res = await req.close();
    return res.statusCode >= 200 && res.statusCode < 300;
  } catch (_) {
    return false;
  }
}

String _genAndStoreId(SharedPreferences prefs, String key) {
  final bytes = List<int>.generate(16, (_) => _secureRandom.nextInt(256));
  final id = base64Url.encode(bytes).substring(0, 22);
  unawaited(prefs.setString(key, id));
  return id;
}

Future<Position?> _safePosition() async {
  try {
    final enabled = await Geolocator.isLocationServiceEnabled();
    if (!enabled) {
      return null;
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.deniedForever ||
        perm == LocationPermission.denied) {
      return null;
    }

    try {
      return await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.best,
        timeLimit: const Duration(seconds: 10),
      );
    } catch (_) {
      final lastKnown = await Geolocator.getLastKnownPosition();
      if (lastKnown != null && _isRecent(lastKnown)) {
        return lastKnown;
      }
      return null;
    }
  } catch (_) {
    return null;
  }
}

bool _isRecent(Position p, {Duration maxAge = const Duration(minutes: 2)}) {
  return DateTime.now().difference(p.timestamp) <= maxAge;
}

Future<void> _pollVictimPingAndNotify({
  required ServiceInstance service,
  required AppConfig cfg,
  required SharedPreferences prefs,
  required String userId,
  required String deviceId,
}) async {
  try {
    final src = Uri.tryParse(cfg.serverUrl.trim());
    if (src == null || src.host.isEmpty) return;
    final uri = Uri(
      scheme: src.scheme,
      host: src.host,
      port: src.hasPort ? src.port : null,
      path: '/api/alerts',
    );

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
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
      final sameVictim = a['userId'] == userId || a['deviceId'] == deviceId;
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
    final requestedAt = (target['victimPingRequestedAt'] ?? '').toString();
    if (id.isEmpty || requestedAt.isEmpty) return;

    final lastId = prefs.getString(kLastVictimPingAlertIdKey) ?? '';
    final lastRequestedAt = prefs.getString(kLastVictimPingAtKey) ?? '';
    if (lastId == id && lastRequestedAt == requestedAt) return;

    await _ackVictimPing(serverUrl: cfg.serverUrl, alertId: id);
    await prefs.setString(kLastVictimPingAlertIdKey, id);
    await prefs.setString(kLastVictimPingAtKey, requestedAt);
    await prefs.setString(kPendingVictimPopupAlertIdKey, id);
    await prefs.setString(
      kPendingVictimPopupAtKey,
      DateTime.now().toUtc().toIso8601String(),
    );

    if (service is AndroidServiceInstance) {
      await service.setForegroundNotificationInfo(
        title: 'Alerto Check-in',
        content: 'Tap to complete your check-in.',
      );
    }

    service.invoke('victim_check_pending', {'alertId': id});
    // Skip notification plugin calls in background isolate for stability.
  } catch (_) {
    // Keep polling resilient.
  }
}

Future<void> _ackVictimPing({
  required String serverUrl,
  required String alertId,
}) async {
  final src = Uri.tryParse(serverUrl.trim());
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

String _randHex(int n) {
  final r = List<int>.generate(n, (_) => _secureRandom.nextInt(256));
  return r.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

Future<void> _cancelLatestSosForSelf(
  AppConfig cfg,
  String userId,
  String deviceId,
  ServiceInstance service,
) async {
  try {
    final src = Uri.tryParse(cfg.serverUrl.trim());
    if (src == null || src.host.isEmpty) return;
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
      final sameVictim = a['userId'] == userId || a['deviceId'] == deviceId;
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
    service.invoke('status', {'message': 'SOS cancelled by voice command'});
  } catch (_) {
    // Ignore failures in background.
  }
}
