import 'package:shared_preferences/shared_preferences.dart';

class AppConfigKeys {
  static const String serverUrl = 'config_server_url';
  static const String dnsHost = 'config_dns_host';
  static const String aesKeyB64 = 'config_aes_key_b64';
  static const String monitoringEnabled = 'monitoring_enabled';
}

class AppConfig {
  final String serverUrl;
  final String dnsHost;
  final String aesKeyB64;
  final bool monitoringEnabled;

  AppConfig({
    required this.serverUrl,
    required this.dnsHost,
    required this.aesKeyB64,
    required this.monitoringEnabled,
  });

  static Future<AppConfig> load(SharedPreferences prefs) async {
    return AppConfig(
      serverUrl: prefs.getString(AppConfigKeys.serverUrl) ?? '',
      dnsHost: prefs.getString(AppConfigKeys.dnsHost) ?? '',
      aesKeyB64: prefs.getString(AppConfigKeys.aesKeyB64) ?? '',
      monitoringEnabled: prefs.getBool(AppConfigKeys.monitoringEnabled) ?? false,
    );
  }

  static Future<void> save(
    SharedPreferences prefs, {
    required String serverUrl,
    required String dnsHost,
    required String aesKeyB64,
  }) async {
    await prefs.setString(AppConfigKeys.serverUrl, serverUrl);
    await prefs.setString(AppConfigKeys.dnsHost, dnsHost);
    await prefs.setString(AppConfigKeys.aesKeyB64, aesKeyB64);
  }

  static Future<void> setMonitoringEnabled(
    SharedPreferences prefs,
    bool enabled,
  ) async {
    await prefs.setBool(AppConfigKeys.monitoringEnabled, enabled);
  }
}
