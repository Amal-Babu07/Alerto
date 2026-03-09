import 'dart:async';
import 'dart:math';
import 'package:sensors_plus/sensors_plus.dart';

class MotionMonitor {
  final int window = 30; // ~30 samples
  final _accBuf = <double>[];
  final _gyroBuf = <double>[];
  StreamSubscription? _accSub;
  StreamSubscription? _gyroSub;

  double currentScore = 0;

  Future<void> start() async {
    try {
      _accSub = accelerometerEventStream().listen((e) {
        final mag = sqrt(e.x * e.x + e.y * e.y + e.z * e.z) / 9.80665; // g
        _push(_accBuf, mag);
        _updateScore();
      }, onError: (_) {});
    } catch (_) {}

    try {
      _gyroSub = gyroscopeEventStream().listen((e) {
        final mag = sqrt(e.x * e.x + e.y * e.y + e.z * e.z);
        _push(_gyroBuf, mag);
        _updateScore();
      }, onError: (_) {});
    } catch (_) {}
  }

  void _push(List<double> buf, double v) {
    buf.add(v);
    if (buf.length > window) buf.removeAt(0);
  }

  void _updateScore() {
    if (_accBuf.isEmpty) return;
    final accVar = _variance(_accBuf);
    final gyroVar = _gyroBuf.isEmpty ? 0.0 : _variance(_gyroBuf);
    final accSpike = _accBuf.last;
    final gyroSpike = _gyroBuf.isEmpty ? 0.0 : _gyroBuf.last;

    final accPart = _normalize(accSpike, 0.2, 2.5).clamp(0, 1);
    final gyroPart = _gyroBuf.isEmpty
        ? 0.0
        : _normalize(gyroSpike, 0.05, 3.0).clamp(0, 1);
    final spikeScore = _gyroBuf.isEmpty
        ? accPart
        : (accPart * 0.6 + gyroPart * 0.4);
    final varScore = _normalize(accVar + gyroVar, 0.01, 1.0).clamp(0, 1);

    currentScore = (spikeScore * 0.7 + varScore * 0.3).clamp(0, 1);
  }

  double _variance(List<double> xs) {
    final mean = xs.reduce((a, b) => a + b) / xs.length;
    final v =
        xs.map((x) => (x - mean) * (x - mean)).reduce((a, b) => a + b) /
        xs.length;
    return v;
  }

  double _normalize(double v, double lo, double hi) {
    return (v - lo) / (hi - lo);
  }

  void dispose() {
    _accSub?.cancel();
    _gyroSub?.cancel();
  }
}
