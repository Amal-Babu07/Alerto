import 'dart:async';
import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:porcupine_flutter/porcupine_manager.dart';
import 'package:porcupine_flutter/porcupine_error.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import '../voice_config.dart';

enum VoiceCommandType { sos, cancel }

class VoiceMonitor {
  PorcupineManager? _manager;
  final List<VoiceCommandType> _pendingCommands = <VoiceCommandType>[];
  final List<VoiceCommandType> _keywordTypes = <VoiceCommandType>[];

  static const String _pvAccessKey = String.fromEnvironment(
    'PV_ACCESS_KEY',
    defaultValue: '',
  );

  Future<void> start() async {
    try {
      if (_pvAccessKey.isEmpty) return;
      final discovered = await _discoverKeywordPaths();
      final keywords = discovered.map((k) => k.path).toList();
      if (keywords.isEmpty) return;
      _keywordTypes
        ..clear()
        ..addAll(discovered.map((k) => k.type));

      _manager = await PorcupineManager.fromKeywordPaths(
        _pvAccessKey,
        keywords,
        _onKeyword,
        sensitivities: List.filled(keywords.length, 0.6),
      );
      await _manager?.start();
    } on PorcupineException {
      // keep app running even if voice not available
    }
  }

  void _onKeyword(int index) {
    if (index < 0 || index >= _keywordTypes.length) {
      _pendingCommands.add(VoiceCommandType.sos);
      return;
    }
    _pendingCommands.add(_keywordTypes[index]);
  }

  VoiceCommandType? consumeAndResetHit() {
    if (_pendingCommands.isEmpty) return null;
    return _pendingCommands.removeAt(0);
  }

  Future<List<_KeywordInfo>> _discoverKeywordPaths() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final triggerPhrase =
          prefs.getString(VoiceConfigKeys.triggerPhrase) ??
          VoiceDefaults.triggerPhrase;
      final cancelPhrase =
          prefs.getString(VoiceConfigKeys.cancelPhrase) ??
          VoiceDefaults.cancelPhrase;

      final manifestContent = await rootBundle.loadString('AssetManifest.json');
      final entries = manifestContent.split('"');
      final assetPaths = entries
          .where((e) => e.endsWith('.ppn') && e.contains('assets/keywords/'))
          .toList();
      if (assetPaths.isEmpty) return <_KeywordInfo>[];

      final dir = await getTemporaryDirectory();
      final outPaths = <_KeywordInfo>[];
      for (final asset in assetPaths) {
        final data = await rootBundle.load(asset);
        final bytes = data.buffer.asUint8List();
        final filename = asset.split('/').last;
        final file = File('${dir.path}/$filename');
        await file.writeAsBytes(bytes, flush: true);
        outPaths.add(
          _KeywordInfo(
            path: file.path,
            type: _inferTypeFromFilename(
              filename: filename,
              triggerPhrase: triggerPhrase,
              cancelPhrase: cancelPhrase,
            ),
          ),
        );
      }
      return outPaths;
    } catch (_) {
      return <_KeywordInfo>[];
    }
  }

  VoiceCommandType _inferTypeFromFilename({
    required String filename,
    required String triggerPhrase,
    required String cancelPhrase,
  }) {
    final lower = filename.toLowerCase();

    final cancelTokens = _extractTokens(cancelPhrase);
    final triggerTokens = _extractTokens(triggerPhrase);

    if (cancelTokens.any(lower.contains)) {
      return VoiceCommandType.cancel;
    }
    if (triggerTokens.any(lower.contains)) {
      return VoiceCommandType.sos;
    }

    if (lower.contains('cancel') ||
        lower.contains('safe') ||
        lower.contains('stop') ||
        lower.contains('false')) {
      return VoiceCommandType.cancel;
    }
    return VoiceCommandType.sos;
  }

  List<String> _extractTokens(String phrase) {
    final cleaned = phrase
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .trim();
    if (cleaned.isEmpty) return const [];
    return cleaned
        .split(RegExp(r'\s+'))
        .where((token) => token.length >= 3)
        .toList();
  }

  void dispose() {
    _manager?.stop();
    _manager?.delete();
  }
}

class _KeywordInfo {
  final String path;
  final VoiceCommandType type;

  const _KeywordInfo({required this.path, required this.type});
}
