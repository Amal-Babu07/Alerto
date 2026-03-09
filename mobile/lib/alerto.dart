import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:android_intent_plus/android_intent.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'dart:async';
import 'background/alert_service.dart';
import 'theme.dart';
import 'screens/splash_screen.dart';
import 'screens/voice_commands_screen.dart';
import 'screens/create_account_screen.dart';
import 'screens/phone_verification_screen.dart';
import 'screens/home_screen.dart';

Future<void> _requestCriticalPermissions() async {
  await Permission.microphone.request();
  if (Platform.isAndroid) {
    await Permission.activityRecognition.request();
    await Permission.notification.request();
  }
}

Future<void> _requestIgnoreBatteryOptimizations() async {
  if (!Platform.isAndroid) return;
  final info = await PackageInfo.fromPlatform();
  final intent = AndroidIntent(
    action: 'android.settings.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS',
    data: 'package:${info.packageName}',
  );
  await intent.launch();
}

Future<void> initializeService() async {
  final service = FlutterBackgroundService();

  await service.configure(
    androidConfiguration: AndroidConfiguration(
      onStart: alertServiceOnStart,
      autoStart: false,
      isForegroundMode: false,
      notificationChannelId: 'alerto_service',
      initialNotificationTitle: 'Alerto active',
      initialNotificationContent: 'Monitoring sensors and keywords',
      foregroundServiceNotificationId: 4041,
    ),
    iosConfiguration: IosConfiguration(
      autoStart: true,
      onForeground: alertServiceOnStart,
      onBackground: null,
    ),
  );
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await _requestCriticalPermissions();
  await initializeService();
  runApp(const AlertoApp());
}

class AlertoApp extends StatelessWidget {
  const AlertoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Alerto',
      theme: AppTheme.darkTheme,
      debugShowCheckedModeBanner: false,
      initialRoute: '/',
      routes: {
        '/': (context) => const SplashScreen(),
        '/home': (context) => const HomeScreen(),
        '/voice-commands': (context) => const VoiceCommandsScreen(),
        '/create-account': (context) => const CreateAccountScreen(),
        '/phone-verification': (context) => const PhoneVerificationScreen(),
        '/status': (context) => Scaffold(
          appBar: AppBar(title: const Text('Alerto Status')),
          body: const _StatusView(),
        ),
      },
    );
  }
}

class _StatusView extends StatefulWidget {
  const _StatusView();

  @override
  State<_StatusView> createState() => _StatusViewState();
}

class _StatusViewState extends State<_StatusView> {
  String _status = 'Initializing...';
  StreamSubscription? _statusSub;

  @override
  void initState() {
    super.initState();
    FlutterBackgroundService().invoke('get_status');
    _statusSub = FlutterBackgroundService().on('status').listen((event) {
      if (!mounted) return;
      setState(() => _status = event?['message'] ?? _status);
    });
  }

  @override
  void dispose() {
    _statusSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Center(child: Text(_status));
  }
}
