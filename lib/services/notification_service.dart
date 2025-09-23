import 'dart:convert';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
// Using external server instead of Cloud Functions

class NotificationService {
  static final FirebaseMessaging _firebaseMessaging = FirebaseMessaging.instance;
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  static final FlutterLocalNotificationsPlugin _localNotifications = FlutterLocalNotificationsPlugin();
  
  static String? _deviceToken;
  static bool _isAdmin = false; // Start in client mode by default
  static String? _username;

  // Config: read from dart-define at build time, fallback to deployed defaults
  static const String _apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://notificationapp.thirdot.com/public/index.php',
  );
  static const String _apiSecret = String.fromEnvironment(
    'API_SECRET',
    defaultValue: '0c9d1f3a7b2c4e6f8a1b2c3d4e5f67890abcdeff1234567890fedcba09876543',
  );
  
  // Initialize the notification service
  static Future<void> initialize() async {
    try {
      // Initialize local notifications
      await _initializeLocalNotifications();
      
      // Request permission for notifications
      NotificationSettings settings = await _firebaseMessaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        provisional: false,
      );
      
      if (settings.authorizationStatus == AuthorizationStatus.authorized) {
        print('User granted permission');
      } else if (settings.authorizationStatus == AuthorizationStatus.provisional) {
        print('User granted provisional permission');
      } else {
        print('User declined or has not accepted permission');
      }
      
      // Get the device token
      _deviceToken = await _firebaseMessaging.getToken();
      print('Device Token: $_deviceToken');
      
      // Load admin status and username from shared preferences
      final prefs = await SharedPreferences.getInstance();
      _isAdmin = prefs.getBool('is_admin') ?? false; // Default to client mode
      _username = prefs.getString('username');
      print('Admin mode: $_isAdmin');
      print('Username: $_username');
      
      // FCM v1 service will automatically handle token refresh
      print('FCM v1 service initialized with automatic token refresh');
      
      // Always register device in Firestore (both admin and client can receive notifications)
      if (_deviceToken != null) {
        print('Attempting to register device in Firestore...');
        try {
          final registered = await _registerDevice().timeout(
            const Duration(seconds: 5),
            onTimeout: () {
              print('Device registration timed out, continuing...');
              return false;
            },
          );
          if (registered) {
            print('Device successfully registered in Firestore');
          } else {
            print('Device registration failed');
          }
        } catch (e) {
          print('Device registration failed: $e');
          // Continue anyway
        }
      } else {
        print('No device token available for registration');
      }
      
      // Set up message handlers
      _setupMessageHandlers();
      
      print('Notification service initialized successfully');
    } catch (e) {
      print('Error initializing notification service: $e');
      // Continue anyway - don't block the app
    }
  }
  
  // Initialize local notifications and create channels
  static Future<void> _initializeLocalNotifications() async {
    const AndroidInitializationSettings initializationSettingsAndroid =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    
    const InitializationSettings initializationSettings = InitializationSettings(
      android: initializationSettingsAndroid,
    );
    
    await _localNotifications.initialize(initializationSettings);
    
    // Create notification channel for high importance notifications
    const AndroidNotificationChannel channel = AndroidNotificationChannel(
      'high_importance_channel',
      'High Importance Notifications',
      description: 'This channel is used for important notifications.',
      importance: Importance.high,
      playSound: true,
    );
    
    await _localNotifications
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(channel);
    
    print('Local notifications initialized with channel: high_importance_channel');
  }
  
  // Register device in Firestore
  static Future<bool> _registerDevice() async {
    if (_deviceToken == null) return false;
    
    try {
      final deviceData = {
        'token': _deviceToken,
        'enabled': false,
        'isAdmin': _isAdmin,
        'registeredAt': FieldValue.serverTimestamp(),
        'lastSeen': FieldValue.serverTimestamp(),
      };
      
      // Add username if available
      if (_username != null) {
        deviceData['username'] = _username;
      }
      
      await _firestore.collection('devices').doc(_deviceToken).set(deviceData);
      print('Device registered successfully in Firestore (isAdmin: $_isAdmin, username: $_username)');
      return true;
    } catch (e) {
      print('Error registering device in Firestore: $e');
      return false;
    }
  }
  
  // Check if current device is registered in Firestore
  static Future<bool> isDeviceRegistered() async {
    if (_deviceToken == null) return false;
    
    try {
      final doc = await _firestore.collection('devices').doc(_deviceToken).get();
      if (doc.exists) {
        print('Device is registered in Firestore');
        return true;
      } else {
        print('Device is NOT registered in Firestore');
        return false;
      }
    } catch (e) {
      print('Error checking device registration: $e');
      return false;
    }
  }
  
  // Force register current device
  static Future<bool> forceRegisterDevice() async {
    if (_deviceToken == null) return false;
    
    print('Force registering device...');
    return await _registerDevice();
  }
  
  // Set up message handlers
  static void _setupMessageHandlers() {
    // Handle background messages
    FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
    
    // Handle foreground messages
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      print('Received foreground message: ${message.notification?.title}');
      _showLocalNotification(message);
    });
    
    // Handle notification tap
    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      print('Notification tapped: ${message.notification?.title}');
      _showNotificationDialog(message);
    });
  }
  
  // Show local notification
  static Future<void> _showLocalNotification(RemoteMessage message) async {
    const AndroidNotificationDetails androidPlatformChannelSpecifics =
        AndroidNotificationDetails(
      'high_importance_channel',
      'High Importance Notifications',
      channelDescription: 'This channel is used for important notifications.',
      importance: Importance.high,
      priority: Priority.high,
      icon: '@drawable/ic_stat_notification',
      showWhen: true,
    );
    
    const NotificationDetails platformChannelSpecifics = NotificationDetails(
      android: androidPlatformChannelSpecifics,
    );
    
    await _localNotifications.show(
      message.hashCode,
      message.notification?.title ?? 'Notification',
      message.notification?.body ?? 'You have a new message',
      platformChannelSpecifics,
    );
    
    print('Local notification displayed: ${message.notification?.title}');
  }
  
  // Show notification dialog overlay
  static void _showNotificationDialog(RemoteMessage message) {
    // This will be implemented in the main app to show overlay
    // For now, we'll store the message to be handled by the UI
    _storeNotificationMessage(message);
  }
  
  // Store notification message for UI to handle
  static void _storeNotificationMessage(RemoteMessage message) {
    // This will be handled by the main app
  }
  
  // Send notification to all enabled devices
  static Future<bool> sendNotificationToAll(String title, String body) async {
    try {
      print('=== sendNotificationToAll() called ===');
      print('Title: $title, Body: $body');
      
      // Get all enabled devices
      print('Querying enabled devices from Firestore...');
      QuerySnapshot devices = await _firestore
          .collection('devices')
          .where('enabled', isEqualTo: true)
          .get();
      
      print('Found ${devices.docs.length} enabled devices');
      
      if (devices.docs.isEmpty) {
        print('ERROR: No enabled devices found');
        return false;
      }
      
      // Send to each device
      List<String> tokens = devices.docs
          .map((doc) => doc.data() as Map<String, dynamic>)
          .map((data) => data['token'] as String)
          .toList();
      
      print('Extracted ${tokens.length} device tokens');
      for (int i = 0; i < tokens.length; i++) {
        print('Token $i: ${tokens[i].substring(0, 20)}...');
      }
      
      // Use external server to avoid bundling service credentials in app
      Map<String, bool> results = {};
      try {
        print('Attempting to send via external server...');
        final requestBody = {
          'title': title,
          'body': body,
          'tokens': tokens,
        };
        print('Request body: ${jsonEncode(requestBody)}');
        print('Tokens being sent: $tokens');
        final response = await http.post(
          Uri.parse('$_apiBaseUrl?path=send-multiple'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'User-Agent': 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36',
            if (_apiSecret.isNotEmpty) 'x-api-key': _apiSecret,
          },
          body: jsonEncode(requestBody),
        );
        
        if (response.statusCode == 200) {
          final data = jsonDecode(response.body);
          print('Server response: $data');
          
          if (data['success'] == true) {
            // Convert server results to our format
            for (final token in tokens) {
              final tokenResult = data['results'][token];
              results[token] = tokenResult != null ? tokenResult['success'] == true : false;
            }
            print('Server send complete. Success: ${data['successCount']}/${data['totalCount']}');
          } else {
            print('Server returned error: ${data['error']}');
            // Mark all as failed
            for (final token in tokens) {
              results[token] = false;
            }
          }
        } else {
          print('Server request failed with status: ${response.statusCode}');
          print('Response body: ${response.body}');
          // Mark all as failed
          for (final token in tokens) {
            results[token] = false;
          }
        }
      } catch (e) {
        print('Server request failed: $e');
        // Mark all as failed
        for (final token in tokens) {
          results[token] = false;
        }
      }
      
      // Check if all notifications were sent successfully
      final successCount = results.values.where((success) => success).length;
      final totalCount = results.length;
      
      print('FCM results: $successCount successful out of $totalCount total');
      print('Success rate: ${(successCount / totalCount * 100).toStringAsFixed(1)}%');
      
      return successCount == totalCount;
    } catch (e) {
      print('ERROR sending notification: $e');
      return false;
    }
  }
  
  // Note: FCM sending is handled by Cloud Functions
  // No need for direct FCM access tokens in the Flutter app
  
  // Toggle admin mode
  static Future<void> toggleAdminMode(bool isAdmin) async {
    try {
      print('Toggling admin mode to: $isAdmin');
      _isAdmin = isAdmin;
      
      // Save to shared preferences first
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('is_admin', isAdmin);
      print('Admin mode saved to preferences: $isAdmin');
      
      if (isAdmin) {
        // Keep device in Firestore but mark as admin
        if (_deviceToken != null) {
          try {
            await _firestore.collection('devices').doc(_deviceToken).update({
              'isAdmin': true,
              'lastSeen': FieldValue.serverTimestamp(),
            });
            print('Device marked as admin in Firestore');
          } catch (e) {
            print('Error updating device in Firestore: $e');
            // Continue anyway
          }
        }
      } else {
        // Register device when switching to client mode
        try {
          await _registerDevice();
          print('Device registered in Firestore');
        } catch (e) {
          print('Error registering device: $e');
          // Continue anyway
        }
      }
      
      print('Admin mode toggle completed successfully');
    } catch (e) {
      print('Error toggling admin mode: $e');
      // Still update the local state even if Firestore fails
      _isAdmin = isAdmin;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('is_admin', isAdmin);
    }
  }
  
  // Get admin status
  static bool get isAdmin => _isAdmin;
  
  // Get device token
  static String? get deviceToken => _deviceToken;
  
  // Get username
  static String? get username => _username;
  
  // Clear username (for testing purposes)
  static Future<void> clearUsername() async {
    try {
      _username = null;
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('username');
      print('Username cleared');
    } catch (e) {
      print('Error clearing username: $e');
    }
  }
  
  // Check if this is the first launch
  static Future<bool> isFirstLaunch() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool('first_launch') ?? true;
    } catch (e) {
      print('Error checking first launch: $e');
      return true; // Default to first launch if error
    }
  }
  
  // Mark app as launched (not first launch anymore)
  static Future<void> markAsLaunched() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('first_launch', false);
      print('App marked as launched');
    } catch (e) {
      print('Error marking app as launched: $e');
    }
  }
  
  // Set username
  static Future<void> setUsername(String username) async {
    try {
      _username = username.trim();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('username', _username!);
      print('Username set: $_username');
      
      // Update device registration with username
      if (_deviceToken != null) {
        await _updateDeviceWithUsername();
      }
    } catch (e) {
      print('Error setting username: $e');
    }
  }
  
  // Load username from preferences
  static Future<void> loadUsername() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _username = prefs.getString('username');
      print('Username loaded: $_username');
    } catch (e) {
      print('Error loading username: $e');
    }
  }
  
  // Update device registration with username
  static Future<void> _updateDeviceWithUsername() async {
    if (_deviceToken == null || _username == null) return;
    
    try {
      await _firestore.collection('devices').doc(_deviceToken).update({
        'username': _username,
        'lastSeen': FieldValue.serverTimestamp(),
      });
      print('Device updated with username: $_username');
    } catch (e) {
      print('Error updating device with username: $e');
    }
  }
  
  // Get enabled devices count
  static Future<int> getEnabledDevicesCount() async {
    try {
      QuerySnapshot devices = await _firestore
          .collection('devices')
          .where('enabled', isEqualTo: true)
          .get();
      return devices.docs.length;
    } catch (e) {
      print('Error getting devices count: $e');
      return 0;
    }
  }
  
  // Toggle device enabled status
  static Future<void> toggleDeviceEnabled(String token, bool enabled) async {
    try {
      await _firestore.collection('devices').doc(token).update({
        'enabled': enabled,
        'lastSeen': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      print('Error toggling device: $e');
    }
  }
  
  // Get all devices
  static Future<List<Map<String, dynamic>>> getAllDevices() async {
    try {
      print('=== getAllDevices() called ===');
      print('Querying Firestore collection: devices');
      QuerySnapshot devices = await _firestore.collection('devices').get();
      print('Firestore query returned ${devices.docs.length} documents');
      
      final result = devices.docs
          .map((doc) => {
                'token': doc.id,
                ...doc.data() as Map<String, dynamic>,
              })
          .toList();
      
      print('Processed ${result.length} devices');
      for (int i = 0; i < result.length; i++) {
        final device = result[i];
        print('Device $i: token=${device['token']?.toString().substring(0, 20)}..., enabled=${device['enabled']}');
      }
      
      return result;
    } catch (e) {
      print('ERROR getting devices: $e');
      return [];
    }
  }
}

// Background message handler
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  print('Handling a background message: ${message.messageId}');
  // Handle background message here
}
