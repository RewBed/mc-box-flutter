import 'dart:async';

import 'package:flutter/material.dart';

import '../models/esp_device.dart';
import '../services/esp_socket_client.dart';
import 'device_settings_screen.dart';

class DeviceInfoScreen extends StatefulWidget {
  const DeviceInfoScreen({
    super.key,
    required this.device,
    required this.socketClient,
    this.initialWifiStatus,
    this.initialEventLog = const <String>[],
  });

  final EspDevice device;
  final EspSocketClient socketClient;
  final Map<String, dynamic>? initialWifiStatus;
  final List<String> initialEventLog;

  @override
  State<DeviceInfoScreen> createState() => _DeviceInfoScreenState();
}

class _DeviceInfoScreenState extends State<DeviceInfoScreen> {
  StreamSubscription<Map<String, dynamic>>? _messagesSubscription;

  Map<String, dynamic>? _wifiStatus;
  String? _lastError;
  late final List<String> _eventLog;

  @override
  void initState() {
    super.initState();
    _wifiStatus = widget.initialWifiStatus == null
        ? null
        : Map<String, dynamic>.from(widget.initialWifiStatus!);
    _eventLog = List<String>.from(widget.initialEventLog);
    _messagesSubscription = widget.socketClient.messages.listen(
      _onSocketMessage,
    );
    widget.socketClient.sendAction('wifi_status');
  }

  @override
  void dispose() {
    _messagesSubscription?.cancel();
    super.dispose();
  }

  void _onSocketMessage(Map<String, dynamic> message) {
    final String type = message['type']?.toString() ?? 'unknown';
    _appendLog('[$type] $message');

    if (!mounted) {
      return;
    }

    if (type == 'wifi_status') {
      setState(() {
        _wifiStatus = message;
      });
      return;
    }

    if (type == 'error') {
      setState(() {
        _lastError = message['message']?.toString() ?? 'Unknown device error';
      });
    }
  }

  void _appendLog(String text) {
    if (!mounted) {
      return;
    }

    final DateTime now = DateTime.now();
    final String timestamp =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';
    setState(() {
      _eventLog.insert(0, '$timestamp $text');
      if (_eventLog.length > 40) {
        _eventLog.removeRange(40, _eventLog.length);
      }
    });
  }

  void _refreshStatus() {
    widget.socketClient.sendAction('wifi_status');
  }

  void _sendPing() {
    widget.socketClient.sendAction('ping', <String, dynamic>{
      'id': DateTime.now().millisecondsSinceEpoch.toString(),
    });
  }

  Future<void> _reconnect() async {
    setState(() {
      _lastError = null;
    });

    try {
      await widget.socketClient.disconnect();
      await widget.socketClient.connect();
      _refreshStatus();
      _appendLog('Reconnected to ${widget.device.wsUri}');
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _lastError = 'Unable to reconnect: $error';
      });
      _appendLog('Reconnect error: $error');
    }
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => DeviceSettingsScreen(
          device: widget.device,
          socketClient: widget.socketClient,
        ),
      ),
    );
    _refreshStatus();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<SocketConnectionState>(
      valueListenable: widget.socketClient.connectionState,
      builder:
          (
            BuildContext context,
            SocketConnectionState connectionState,
            Widget? child,
          ) {
            final bool connected =
                connectionState == SocketConnectionState.connected;

            return Scaffold(
              appBar: AppBar(
                title: const Text('Информация'),
                actions: <Widget>[
                  IconButton(
                    onPressed: connected ? _refreshStatus : null,
                    icon: const Icon(Icons.refresh),
                    tooltip: 'Обновить',
                  ),
                ],
              ),
              body: ListView(
                padding: const EdgeInsets.all(12),
                children: <Widget>[
                  _buildConnectionCard(connectionState),
                  const SizedBox(height: 10),
                  _buildActionButtons(connected),
                  if (_lastError != null) ...<Widget>[
                    const SizedBox(height: 10),
                    Card(
                      color: Theme.of(context).colorScheme.errorContainer,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          _lastError!,
                          style: TextStyle(
                            color: Theme.of(
                              context,
                            ).colorScheme.onErrorContainer,
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  _buildStatusCard(),
                  const SizedBox(height: 10),
                  _buildEventLogCard(),
                ],
              ),
            );
          },
    );
  }

  Widget _buildConnectionCard(SocketConnectionState connectionState) {
    final Color statusColor = switch (connectionState) {
      SocketConnectionState.connected => Colors.green,
      SocketConnectionState.connecting => Colors.orange,
      SocketConnectionState.disconnected => Colors.redAccent,
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  connectionState == SocketConnectionState.connected
                      ? Icons.check_circle
                      : Icons.link_off,
                  color: statusColor,
                ),
                const SizedBox(width: 8),
                Text(switch (connectionState) {
                  SocketConnectionState.connected => 'Connected',
                  SocketConnectionState.connecting => 'Connecting...',
                  SocketConnectionState.disconnected => 'Disconnected',
                }),
              ],
            ),
            const SizedBox(height: 10),
            Text('Host: ${widget.device.ip}'),
            Text('WebSocket: ${widget.device.wsUri}'),
            if (widget.device.chipId.isNotEmpty)
              Text('Chip ID: ${widget.device.chipId}'),
          ],
        ),
      ),
    );
  }

  Widget _buildActionButtons(bool connected) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: <Widget>[
        FilledButton.icon(
          onPressed: connected ? _sendPing : null,
          icon: const Icon(Icons.health_and_safety_outlined),
          label: const Text('Ping'),
        ),
        OutlinedButton.icon(
          onPressed: connected ? _refreshStatus : null,
          icon: const Icon(Icons.info_outline),
          label: const Text('Refresh status'),
        ),
        OutlinedButton.icon(
          onPressed: _reconnect,
          icon: const Icon(Icons.restart_alt),
          label: const Text('Reconnect'),
        ),
        OutlinedButton.icon(
          onPressed: connected ? _openSettings : null,
          icon: const Icon(Icons.settings),
          label: const Text('Settings'),
        ),
      ],
    );
  }

  Widget _buildStatusCard() {
    final Map<String, dynamic>? status = _wifiStatus;
    if (status == null) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(12),
          child: Text('No device status yet.'),
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              'Device Status',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text('STA connected: ${_asBool(status['sta_connected'])}'),
            Text('STA SSID: ${status['sta_ssid'] ?? ''}'),
            Text('STA IP: ${status['sta_ip'] ?? ''}'),
            Text('AP enabled: ${_asBool(status['ap_enabled'])}'),
            Text('AP SSID: ${status['ap_ssid'] ?? ''}'),
            Text('AP IP: ${status['ap_ip'] ?? ''}'),
            Text('AP clients: ${status['ap_clients'] ?? 0}'),
            Text('Setup AP only: ${_asBool(status['setup_ap_only'])}'),
          ],
        ),
      ),
    );
  }

  Widget _buildEventLogCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              'Recent Events',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            if (_eventLog.isEmpty) const Text('No events yet.'),
            ..._eventLog.map(
              (String row) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(row, style: const TextStyle(fontSize: 12)),
              ),
            ),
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
}
