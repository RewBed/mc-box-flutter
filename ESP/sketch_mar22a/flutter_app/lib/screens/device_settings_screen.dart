import 'dart:async';

import 'package:flutter/material.dart';

import '../models/esp_device.dart';
import '../services/esp_socket_client.dart';

class DeviceSettingsScreen extends StatefulWidget {
  const DeviceSettingsScreen({
    super.key,
    required this.device,
    required this.socketClient,
  });

  final EspDevice device;
  final EspSocketClient socketClient;

  @override
  State<DeviceSettingsScreen> createState() => _DeviceSettingsScreenState();
}

class _DeviceSettingsScreenState extends State<DeviceSettingsScreen> {
  StreamSubscription<Map<String, dynamic>>? _messagesSubscription;

  Map<String, dynamic>? _wifiStatus;
  List<String> _savedNetworks = <String>[];
  List<Map<String, dynamic>> _visibleNetworks = <Map<String, dynamic>>[];

  bool _loadingVisible = false;
  bool _loadingSaved = false;

  @override
  void initState() {
    super.initState();
    _messagesSubscription = widget.socketClient.messages.listen(
      _onSocketMessage,
    );
    _loadInitialData();
  }

  @override
  void dispose() {
    _messagesSubscription?.cancel();
    super.dispose();
  }

  void _loadInitialData() {
    widget.socketClient.sendAction('wifi_status');
    _refreshSavedNetworks();
    _scanVisibleNetworks();
  }

  void _onSocketMessage(Map<String, dynamic> message) {
    final String type = message['type']?.toString() ?? '';
    if (!mounted) {
      return;
    }

    if (type == 'wifi_status') {
      setState(() {
        _wifiStatus = message;
      });
      return;
    }

    if (type == 'saved_wifi_list') {
      final List<String> list = <String>[];
      final dynamic items = message['items'];
      if (items is List) {
        for (final dynamic item in items) {
          list.add(item.toString());
        }
      }
      setState(() {
        _savedNetworks = list;
        _loadingSaved = false;
      });
      return;
    }

    if (type == 'visible_wifi_list') {
      final List<Map<String, dynamic>> list = <Map<String, dynamic>>[];
      final dynamic items = message['items'];
      if (items is List) {
        for (final dynamic item in items) {
          if (item is Map<String, dynamic>) {
            list.add(item);
          } else if (item is Map) {
            list.add(item.cast<String, dynamic>());
          }
        }
      }
      setState(() {
        _visibleNetworks = list;
        _loadingVisible = false;
      });
      return;
    }

    if (type == 'ok') {
      _showSnackBar(message['message']?.toString() ?? 'Done');
      return;
    }

    if (type == 'error') {
      _showSnackBar(message['message']?.toString() ?? 'Unknown error');
      setState(() {
        _loadingSaved = false;
        _loadingVisible = false;
      });
    }
  }

  void _showSnackBar(String text) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  void _refreshSavedNetworks() {
    setState(() {
      _loadingSaved = true;
    });
    widget.socketClient.sendAction('get_saved_wifi');
  }

  void _scanVisibleNetworks() {
    setState(() {
      _loadingVisible = true;
    });
    widget.socketClient.sendAction('scan_wifi');
  }

  Future<void> _deleteNetwork(String ssid) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Delete network'),
          content: Text('Delete "$ssid" from saved networks?'),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );

    if (confirmed != true) {
      return;
    }

    widget.socketClient.sendAction('delete_wifi', <String, dynamic>{
      'ssid': ssid,
    });
  }

  Future<void> _editNetworkPassword(String ssid) async {
    final TextEditingController passwordController = TextEditingController();

    final bool? shouldSave = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: Text('Update password: $ssid'),
          content: TextField(
            controller: passwordController,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              labelText: 'Password',
            ),
            obscureText: true,
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Save'),
            ),
          ],
        );
      },
    );

    final String password = passwordController.text;
    passwordController.dispose();

    if (shouldSave != true) {
      return;
    }

    widget.socketClient.sendAction('save_wifi', <String, dynamic>{
      'ssid': ssid,
      'password': password,
    });
  }

  Future<void> _addNetworkManually() async {
    final TextEditingController ssidController = TextEditingController();
    final TextEditingController passwordController = TextEditingController();

    final bool? shouldSave = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Add Wi-Fi network'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              TextField(
                controller: ssidController,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  labelText: 'SSID',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: passwordController,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  labelText: 'Password',
                ),
                obscureText: true,
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Save'),
            ),
          ],
        );
      },
    );

    final String ssid = ssidController.text.trim();
    final String password = passwordController.text;
    ssidController.dispose();
    passwordController.dispose();

    if (shouldSave != true || ssid.isEmpty) {
      return;
    }

    widget.socketClient.sendAction('save_wifi', <String, dynamic>{
      'ssid': ssid,
      'password': password,
    });
  }

  Future<void> _saveVisibleNetwork(Map<String, dynamic> network) async {
    final String ssid = network['ssid']?.toString() ?? '';
    if (ssid.isEmpty) {
      return;
    }

    final bool secure = _asBool(network['secure']);
    if (!secure) {
      widget.socketClient.sendAction('save_wifi', <String, dynamic>{
        'ssid': ssid,
        'password': '',
      });
      return;
    }

    final TextEditingController passwordController = TextEditingController();
    final bool? shouldSave = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: Text('Password for $ssid'),
          content: TextField(
            controller: passwordController,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              labelText: 'Password',
            ),
            obscureText: true,
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Save'),
            ),
          ],
        );
      },
    );

    final String password = passwordController.text;
    passwordController.dispose();

    if (shouldSave != true) {
      return;
    }

    widget.socketClient.sendAction('save_wifi', <String, dynamic>{
      'ssid': ssid,
      'password': password,
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool connected = widget.socketClient.isConnected;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Device Settings'),
        actions: <Widget>[
          IconButton(
            onPressed: connected ? _loadInitialData : null,
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: connected ? _addNetworkManually : null,
        icon: const Icon(Icons.add),
        label: const Text('Add network'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: <Widget>[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('Device: ${widget.device.name}'),
                  Text('Host: ${widget.device.ip}:${widget.device.wsPort}'),
                  Text('Socket connected: $connected'),
                  const SizedBox(height: 8),
                  if (_wifiStatus != null) ...<Widget>[
                    Text('STA: ${_asBool(_wifiStatus!['sta_connected'])}'),
                    Text('STA SSID: ${_wifiStatus!['sta_ssid'] ?? ''}'),
                    Text('STA IP: ${_wifiStatus!['sta_ip'] ?? ''}'),
                    Text('AP: ${_asBool(_wifiStatus!['ap_enabled'])}'),
                    Text('AP clients: ${_wifiStatus!['ap_clients'] ?? 0}'),
                  ] else
                    const Text('No device status yet'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          _buildSavedNetworksSection(connected),
          const SizedBox(height: 10),
          _buildVisibleNetworksSection(connected),
        ],
      ),
    );
  }

  Widget _buildSavedNetworksSection(bool connected) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Expanded(
                  child: Text(
                    'Saved networks',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  onPressed: connected ? _refreshSavedNetworks : null,
                  icon: const Icon(Icons.refresh),
                  tooltip: 'Refresh saved',
                ),
              ],
            ),
            if (_loadingSaved)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: LinearProgressIndicator(),
              ),
            if (_savedNetworks.isEmpty)
              const Text('No saved networks')
            else
              ..._savedNetworks.map(
                (String ssid) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.wifi),
                  title: Text(ssid),
                  trailing: Wrap(
                    spacing: 4,
                    children: <Widget>[
                      IconButton(
                        onPressed: connected
                            ? () => _editNetworkPassword(ssid)
                            : null,
                        icon: const Icon(Icons.edit_outlined),
                        tooltip: 'Edit password',
                      ),
                      IconButton(
                        onPressed: connected
                            ? () => _deleteNetwork(ssid)
                            : null,
                        icon: const Icon(Icons.delete_outline),
                        tooltip: 'Delete',
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildVisibleNetworksSection(bool connected) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Expanded(
                  child: Text(
                    'Visible networks',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: connected ? _scanVisibleNetworks : null,
                  icon: const Icon(Icons.radar),
                  label: const Text('Scan'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_loadingVisible)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: LinearProgressIndicator(),
              ),
            if (_visibleNetworks.isEmpty)
              const Text('No visible networks')
            else
              ..._visibleNetworks.map((Map<String, dynamic> network) {
                final String ssid = network['ssid']?.toString() ?? '';
                final int rssi = _asInt(network['rssi']);
                final bool secure = _asBool(network['secure']);
                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    secure ? Icons.lock_outline : Icons.lock_open_outlined,
                  ),
                  title: Text(ssid),
                  subtitle: Text('RSSI: $rssi dBm'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: connected ? () => _saveVisibleNetwork(network) : null,
                );
              }),
          ],
        ),
      ),
    );
  }

  bool _asBool(dynamic value) {
    return switch (value) {
      bool v => v,
      String v => v.toLowerCase() == 'true',
      num v => v != 0,
      _ => false,
    };
  }

  int _asInt(dynamic value) {
    return switch (value) {
      int v => v,
      String v => int.tryParse(v) ?? 0,
      num v => v.toInt(),
      _ => 0,
    };
  }
}
