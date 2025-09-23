import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:cloud_functions/cloud_functions.dart';

import 'services/notification_service.dart';
import 'screens/splash_screen.dart';
import 'screens/admin_screen.dart';
import 'screens/client_screen.dart';
import 'widgets/notification_overlay.dart';
import 'widgets/username_dialog.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();

  // Only use emulator in debug mode
  const useLocalEmulator = false; // change to true only for local testing
  if (useLocalEmulator) {
    FirebaseFunctions.instanceFor(region: 'us-central1')
        .useFunctionsEmulator('192.168.43.215', 5001);
  }

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key, this.forcedAdmin, this.hideModeToggle = false});

  // If null, app behaves as current mixed-mode app.
  // If true, force admin-only UI. If false, force client-only UI.
  final bool? forcedAdmin;
  final bool hideModeToggle;

  @override
  Widget build(BuildContext context) {
    final String appTitle = forcedAdmin == null
        ? 'Notification App'
        : (forcedAdmin! ? 'Notification Admin' : 'Notification Client');

    return MaterialApp(
      title: appTitle,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
      ),
      home: const SplashScreen(),
      routes: {
        '/home': (context) => HomeScreen(
              forcedAdmin: forcedAdmin,
              hideToggle: hideModeToggle,
            ),
      },
      debugShowCheckedModeBanner: false,
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.forcedAdmin, this.hideToggle = false});

  // If null, use persisted value from NotificationService.
  final bool? forcedAdmin;
  final bool hideToggle;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _isAdmin = false;
  bool _showNotificationOverlay = false;
  String _notificationTitle = '';
  String _notificationBody = '';
  final TextEditingController _pinController = TextEditingController();
  bool _isLoading = true;
  bool _needsUsername = false;

  @override
  void initState() {
    super.initState();
    _isAdmin = widget.forcedAdmin ?? NotificationService.isAdmin;
    _setupMessageHandlers();
    _checkUsernameRequirement();
  }

  Future<void> _checkUsernameRequirement() async {
    // If we're in admin mode, no username required
    if (_isAdmin) {
      setState(() {
        _isLoading = false;
      });
      return;
    }
    
    // For client mode, check if username exists
    final username = NotificationService.username;
    if (username == null || username.isEmpty) {
      setState(() {
        _needsUsername = true;
        _isLoading = false;
      });
    } else {
      setState(() {
        _isLoading = false;
      });
    }
  }

  void _setupMessageHandlers() {
    // Foreground messages
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      if (!_isAdmin) _showNotificationDialog(message);
    });

    // When tapped
    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      if (!_isAdmin) _showNotificationDialog(message);
    });
  }

  void _showNotificationDialog(RemoteMessage message) {
    setState(() {
      _notificationTitle = message.notification?.title ?? 'Notification';
      _notificationBody =
          message.notification?.body ?? 'You have a new message';
      _showNotificationOverlay = true;
    });
  }

  void _dismissNotification() {
    setState(() => _showNotificationOverlay = false);
  }

  Future<void> _showUsernameDialog() async {
    final username = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) => const UsernameDialog(),
    );
    
    if (username != null && username.isNotEmpty) {
      // Save username
      await NotificationService.setUsername(username);
      setState(() {
        _needsUsername = false;
      });
    }
  }


  @override
  Widget build(BuildContext context) {
    // Show loading screen while checking username requirement
    if (_isLoading) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    // Show username dialog if needed for client mode
    if (_needsUsername && !_isAdmin) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _showUsernameDialog();
      });
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    return Scaffold(
      body: Stack(
        children: [
          _isAdmin
              ? AdminScreen(onToggleMode: null)
              : ClientScreen(onToggleMode: null),

          // Notification overlay
          if (_showNotificationOverlay)
            NotificationOverlay(
              title: _notificationTitle,
              body: _notificationBody,
              onDismiss: _dismissNotification,
            ),
        ],
      ),
    );
  }
}
