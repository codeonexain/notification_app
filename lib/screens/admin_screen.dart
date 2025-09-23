import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
// Removed FCM v1 service import - using Cloud Functions instead

class AdminScreen extends StatefulWidget {
  final VoidCallback? onToggleMode;
  
  const AdminScreen({super.key, this.onToggleMode});

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  final TextEditingController _messageController = TextEditingController();
  bool _isSending = false;
  int _enabledDevicesCount = 0;
  List<Map<String, dynamic>> _devices = [];
  final List<TextEditingController> _presetControllers =
      List.generate(5, (_) => TextEditingController());
  int? _sendingPresetIndex; // Track which preset is being sent (null = none)

  @override
  void initState() {
    super.initState();
    // Ensure system navigation bar is visible on this screen
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _loadDevices();
    _loadPresetMessages();
    // Add listener to update character count
    _messageController.addListener(() {
      setState(() {
        // This will trigger a rebuild to update the character count
      });
    });
  }

  @override
  void dispose() {
    _messageController.dispose();
    for (final c in _presetControllers) {
      c.dispose();
    }
    super.dispose();
  }
  
  

  Future<void> _loadDevices() async {
    try {
      final devices = await NotificationService.getAllDevices();
      final enabledCount = await NotificationService.getEnabledDevicesCount();
      
      setState(() {
        _devices = devices;
        _enabledDevicesCount = enabledCount;
      });
    } catch (e) {
    }
  }

  Future<void> _loadPresetMessages() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getStringList('preset_messages');
      final defaults = [
        'Please visit the office at your earliest convenience.',
        'Your request has been approved.',
        'Reminder: Meeting starts in 10 minutes.',
        'System maintenance will occur tonight at 11 PM.',
        'Kindly acknowledge receipt of this message.',
      ];
      final messages = (stored != null && stored.length == 5) ? stored : defaults;
      for (int i = 0; i < 5; i++) {
        _presetControllers[i].text = messages[i];
      }
    } catch (e) {
      // Ignore and keep defaults
    }
  }

  Future<void> _savePresetMessages() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = _presetControllers.map((c) => c.text.trim()).toList();
      await prefs.setStringList('preset_messages', list);
    } catch (e) {
      // Ignore
    }
  }

  Future<void> _sendPreset(int index) async {
    final text = _presetControllers[index].text.trim();
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Preset message is empty'), backgroundColor: Colors.orange),
      );
      return;
    }

    setState(() { _sendingPresetIndex = index; });
    await _savePresetMessages();
    try {
      final success = await NotificationService.sendNotificationToAll('Admin Alert', text);
      // Intentionally no SnackBars for success or failure
    } catch (e) {
      // Intentionally suppress error SnackBar for preset send
    } finally {
      if (mounted) setState(() { _sendingPresetIndex = null; });
    }
  }

  Future<void> _sendNotification() async {
    // Validate message
    if (_messageController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a message before sending notification.'),
          backgroundColor: Colors.orange,
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }
    
    setState(() {
      _isSending = true;
    });

    try {
      final success = await NotificationService.sendNotificationToAll(
        "Admin Alert",
        _messageController.text.trim(),
      );

      if (success) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Notification sent successfully!'),
            backgroundColor: Colors.green,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Failed to send notification. Check debug logs for details.'),
            backgroundColor: Colors.red,
            duration: Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      setState(() {
        _isSending = false;
      });
    }
  }


  Future<void> _toggleDeviceEnabled(String token, bool enabled) async {
    await NotificationService.toggleDeviceEnabled(token, enabled);
    _loadDevices(); // Refresh the list
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Center(
          child: Text('Admin Panel'),
        ),
        backgroundColor: Colors.red,
        foregroundColor: Colors.white,
        actions: [],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Status Card
            Card(
              color: Colors.blue.shade50,
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  children: [
                    const Icon(
                      Icons.admin_panel_settings,
                      size: 48,
                      color: Colors.blue,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Admin Mode Active',
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        color: Colors.blue,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Enabled Devices: $_enabledDevicesCount',
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  ],
                ),
              ),
            ),
            
            const SizedBox(height: 24),

            // Quick Preset Messages
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.quickreply, color: Colors.blue),
                        const SizedBox(width: 8),
                        Text(
                          'Quick Messages (Editable)',
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ListView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: 5,
                      itemBuilder: (context, index) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6.0),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: 36,
                                child: CircleAvatar(
                                  radius: 16,
                                  backgroundColor: Colors.blue.shade50,
                                  child: Text('${index + 1}', style: const TextStyle(color: Colors.blue)),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: SizedBox(
                                  height: 40,
                                  child: TextField(
                                    controller: _presetControllers[index],
                                    maxLines: 1,
                                    decoration: InputDecoration(
                                      hintText: 'Preset ${index + 1}',
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      filled: true,
                                      fillColor: Colors.grey.shade50,
                                      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              SizedBox(
                                height: 40,
                                child: ElevatedButton(
                                  onPressed: _isSending || _sendingPresetIndex != null ? null : () => _sendPreset(index),
                                  style: ElevatedButton.styleFrom(
                                    minimumSize: const Size(64, 36),
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                    backgroundColor: Colors.red,
                                    foregroundColor: Colors.white,
                                  ),
                                  child: _sendingPresetIndex == index
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(strokeWidth: 2, valueColor: AlwaysStoppedAnimation<Color>(Colors.white)),
                                        )
                                      : const Text('Send'),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
            
            // Removed free-form message input and global send button; using preset sends only
            
            // Devices List
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                                            Text(
                      'Registered Devices:',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                        IconButton(
                          icon: const Icon(Icons.refresh),
                          onPressed: _loadDevices,
                          tooltip: 'Refresh Devices',
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.blue.shade50,
                            foregroundColor: Colors.blue,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: _devices.isEmpty ? 100 : (_devices.length * 80.0).clamp(100.0, 400.0), // Dynamic height with min 100, max 400
                      child: _devices.isEmpty
                          ? const Center(
                              child: Text('No devices registered yet'),
                            )
                          : ListView.builder(
                              itemCount: _devices.length,
                              itemBuilder: (context, index) {
                                final device = _devices[index];
                                final token = device['token'] as String;
                                final enabled = device['enabled'] as bool? ?? false;
                                final registeredAt = device['registeredAt'];
                                final username = device['username'] as String?;
                                
                                final isAdmin = device['isAdmin'] as bool? ?? false;
                                
                                // Determine display name
                                String displayName;
                                String subtitle;
                                
                                if (username != null && username.isNotEmpty) {
                                  displayName = username;
                                  subtitle = 'Token: ${token.substring(0, 20)}...';
                                } else {
                                  displayName = 'Admin${index + 1}';
                                  subtitle = 'Token: ${token.substring(0, 20)}...';
                                }
                                
                                return Card(
                                  margin: const EdgeInsets.symmetric(vertical: 4),
                                  child: ListTile(
                                    leading: Icon(
                                      enabled ? Icons.check_circle : Icons.cancel,
                                      color: enabled ? Colors.green : Colors.red,
                                    ),
                                    title: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            displayName,
                                            style: const TextStyle(fontWeight: FontWeight.bold),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        if (isAdmin) ...[
                                          const SizedBox(width: 8),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: Colors.red,
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: const Text(
                                              'ADMIN',
                                              style: TextStyle(
                                                color: Colors.white,
                                                fontSize: 10,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    subtitle: Text(
                                      subtitle,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    trailing: isAdmin 
                                        ? const Icon(Icons.admin_panel_settings, color: Colors.red)
                                        : Switch(
                                            value: enabled,
                                            onChanged: (value) => _toggleDeviceEnabled(token, value),
                                            activeColor: Colors.green,
                                          ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            ),
            
            const SizedBox(height: 16),
            
            
            // Bottom padding for better scrolling
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }
}
