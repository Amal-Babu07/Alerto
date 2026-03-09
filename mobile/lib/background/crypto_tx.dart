import 'dart:convert';
import 'dart:io';
import 'package:cryptography/cryptography.dart';
import 'package:http/http.dart' as http;

/// Handles encrypted transmission of SOS alerts via HTTPS and UDP fallback.
/// Uses AES-256-GCM for encryption and base32 encoding for UDP DNS-like packets.
class CryptoTx {
  final String serverHttpsUrl;
  final String dnsServerHost;
  final int dnsServerPort;
  final String aesKeyB64;

  CryptoTx({
    required this.serverHttpsUrl,
    required this.dnsServerHost,
    required this.dnsServerPort,
    required this.aesKeyB64,
  });

  /// Encrypts and sends the payload via HTTPS or UDP based on connectivity.
  Future<bool> sendEncrypted(
    Map<String, dynamic> payload, {
    required bool preferHttps,
  }) async {
    if (aesKeyB64.isEmpty) {
      return false;
    }

    final encrypted = await _encryptAesGcm(payload);

    if (preferHttps) {
      return await _sendHttps(encrypted);
    } else {
      return await _sendUdp(encrypted);
    }
  }

  /// Encrypts payload using AES-256-GCM.
  Future<Map<String, String>> _encryptAesGcm(
    Map<String, dynamic> payload,
  ) async {
    final algorithm = AesGcm.with256bits();
    final keyBytes = base64.decode(aesKeyB64);
    final secretKey = SecretKey(keyBytes);

    final plaintext = utf8.encode(json.encode(payload));
    final nonce = algorithm.newNonce();

    final secretBox = await algorithm.encrypt(
      plaintext,
      secretKey: secretKey,
      nonce: nonce,
    );

    return {
      'n': base64.encode(secretBox.nonce),
      'c': base64.encode(secretBox.cipherText),
      't': base64.encode(secretBox.mac.bytes),
    };
  }

  /// Sends encrypted payload via HTTPS POST.
  Future<bool> _sendHttps(Map<String, String> encrypted) async {
    try {
      final response = await http
          .post(
            Uri.parse(serverHttpsUrl),
            headers: {'Content-Type': 'application/json'},
            body: json.encode(encrypted),
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode != 200) {
        throw Exception('HTTP ${response.statusCode}');
      }
      return true;
    } catch (e) {
      // Silent fail - alert still attempted
      // Errors are ignored to ensure app continues monitoring
      return false;
    }
  }

  /// Sends encrypted payload via UDP port 53 (DNS-like fallback).
  /// Uses base32 encoding to make it look like a DNS query.
  Future<bool> _sendUdp(Map<String, String> encrypted) async {
    try {
      if (dnsServerHost.isEmpty) return false;
      final packed = json.encode(encrypted);
      final base32Encoded = _base32Encode(utf8.encode(packed));

      final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.send(
        utf8.encode(base32Encoded),
        InternetAddress(dnsServerHost),
        dnsServerPort,
      );

      await Future.delayed(const Duration(milliseconds: 500));
      socket.close();
      return true;
    } catch (e) {
      // Silent fail - alert still attempted
      // Errors are ignored to ensure app continues monitoring
      return false;
    }
  }

  /// Simple base32 encoding (RFC 4648).
  String _base32Encode(List<int> data) {
    const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
    final buffer = StringBuffer();
    int bits = 0;
    int value = 0;

    for (final byte in data) {
      value = (value << 8) | byte;
      bits += 8;

      while (bits >= 5) {
        buffer.write(alphabet[(value >> (bits - 5)) & 0x1F]);
        bits -= 5;
      }
    }

    if (bits > 0) {
      buffer.write(alphabet[(value << (5 - bits)) & 0x1F]);
    }

    // Padding
    while (buffer.length % 8 != 0) {
      buffer.write('=');
    }

    return buffer.toString();
  }
}
