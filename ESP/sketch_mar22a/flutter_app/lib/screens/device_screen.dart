import 'dart:async';

import 'package:flutter/material.dart';

import '../models/esp_device.dart';
import '../services/esp_socket_client.dart';
import 'device_info_screen.dart';
import 'device_settings_screen.dart';

class DeviceScreen extends StatefulWidget {
  const DeviceScreen({super.key, required this.device});

  final EspDevice device;

  @override
  State<DeviceScreen> createState() => _DeviceScreenState();
}

class _DeviceScreenState extends State<DeviceScreen> {
  late final EspSocketClient _socketClient;

  StreamSubscription<Map<String, dynamic>>? _messagesSubscription;
  Map<String, dynamic>? _wifiStatus;
  String? _lastError;
  int? _selectedLedR;
  int? _selectedLedG;
  int? _selectedLedB;
  final List<String> _eventLog = <String>[];

  @override
  void initState() {
    super.initState();
    _socketClient = EspSocketClient(
      host: widget.device.ip,
      port: widget.device.wsPort,
    );
    _messagesSubscription = _socketClient.messages.listen(_onSocketMessage);
    _connect();
  }

  @override
  void dispose() {
    _messagesSubscription?.cancel();
    unawaited(_socketClient.dispose());
    super.dispose();
  }

  Future<void> _connect() async {
    setState(() {
      _lastError = null;
    });

    try {
      await _socketClient.connect();
      _socketClient.sendAction('wifi_status');
      _socketClient.sendAction('get_led_state');
      _appendLog('Connected to ${widget.device.wsUri}');
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _lastError = 'Unable to connect: $error';
      });
      _appendLog('Connection error: $error');
    }
  }

  void _onSocketMessage(Map<String, dynamic> message) {
    final String type = message['type']?.toString() ?? 'unknown';
    _appendLog('[$type] $message');

    if (type == 'wifi_status') {
      if (!mounted) {
        return;
      }
      setState(() {
        _wifiStatus = message;
      });
      return;
    }

    if (type == 'led_state') {
      if (!mounted) {
        return;
      }
      setState(() {
        _selectedLedR = _asInt(message['r']);
        _selectedLedG = _asInt(message['g']);
        _selectedLedB = _asInt(message['b']);
      });
      return;
    }

    if (type == 'error') {
      if (!mounted) {
        return;
      }
      setState(() {
        _lastError = message['message']?.toString() ?? 'Unknown device error';
      });
    }
  }

  int _asInt(dynamic value) {
    return switch (value) {
      int v => v,
      num v => v.toInt(),
      String v => int.tryParse(v) ?? 0,
      _ => 0,
    };
  }

  void _sendLedColor(int r, int g, int b) {
    if (!_socketClient.isConnected) {
      return;
    }

    _socketClient.sendAction('set_led_color', <String, dynamic>{
      'r': r,
      'g': g,
      'b': b,
    });
  }

  bool _isSelectedColor(int r, int g, int b) {
    return _selectedLedR == r && _selectedLedG == g && _selectedLedB == b;
  }

  String _ledStatusLabel() {
    if (_selectedLedR == null ||
        _selectedLedG == null ||
        _selectedLedB == null) {
      return 'No color selected';
    }

    return 'LED: RGB(${_selectedLedR!}, ${_selectedLedG!}, ${_selectedLedB!})';
  }

  void _appendLog(String text) {
    if (!mounted) {
      return;
    }

    final String timestamp = TimeOfDay.fromDateTime(
      DateTime.now(),
    ).format(context);
    setState(() {
      _eventLog.insert(0, '$timestamp $text');
      if (_eventLog.length > 20) {
        _eventLog.removeRange(20, _eventLog.length);
      }
    });
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => DeviceSettingsScreen(
          device: widget.device,
          socketClient: _socketClient,
        ),
      ),
    );
    _socketClient.sendAction('wifi_status');
    _socketClient.sendAction('get_led_state');
  }

  Future<void> _openInfo() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => DeviceInfoScreen(
          device: widget.device,
          socketClient: _socketClient,
          initialWifiStatus: _wifiStatus,
          initialEventLog: _eventLog,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<SocketConnectionState>(
      valueListenable: _socketClient.connectionState,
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
                title: Text(widget.device.name),
                actions: <Widget>[
                  IconButton(
                    onPressed: _openInfo,
                    icon: const Icon(Icons.info_outline),
                    tooltip: 'Information',
                  ),
                  IconButton(
                    onPressed: connected ? _openSettings : null,
                    icon: const Icon(Icons.settings),
                    tooltip: 'Device settings',
                  ),
                ],
              ),
              body: ListView(
                padding: const EdgeInsets.all(12),
                children: <Widget>[
                  _buildHeaderCard(connectionState),
                  const SizedBox(height: 12),
                  _buildOreButtons(connected),
                  if (_lastError != null) ...<Widget>[
                    const SizedBox(height: 12),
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
                ],
              ),
            );
          },
    );
  }

  Widget _buildHeaderCard(SocketConnectionState connectionState) {
    final Color statusColor = switch (connectionState) {
      SocketConnectionState.connected => Colors.green,
      SocketConnectionState.connecting => Colors.orange,
      SocketConnectionState.disconnected => Colors.redAccent,
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: <Widget>[
            Icon(Icons.videogame_asset, color: statusColor),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text(
                    'Device control panel',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(switch (connectionState) {
                    SocketConnectionState.connected => 'Connection active',
                    SocketConnectionState.connecting => 'Connecting...',
                    SocketConnectionState.disconnected => 'No connection',
                  }),
                  const SizedBox(height: 2),
                  Text(_ledStatusLabel()),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOreButtons(bool connected) {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: 1.08,
      children: <Widget>[
        _OreCubeButton(
          label: 'Redstone',
          subtitle: 'RGB 255,0,0',
          imageAsset: 'assets/boxes/Redstone.png',
          blockColor: const Color(0xFF5E5855),
          oreColor: const Color(0xFFFF0000),
          selected: _isSelectedColor(255, 0, 0),
          onTap: connected ? () => _sendLedColor(255, 0, 0) : null,
        ),
        _OreCubeButton(
          label: 'Diamond',
          subtitle: 'RGB 74,232,224',
          imageAsset: 'assets/boxes/Diamond.png',
          blockColor: const Color(0xFF5B6B72),
          oreColor: const Color(0xFF4AE8E0),
          selected: _isSelectedColor(74, 232, 224),
          onTap: connected ? () => _sendLedColor(74, 232, 224) : null,
        ),
        _OreCubeButton(
          label: 'Lapis',
          subtitle: 'RGB 0,0,255',
          imageAsset: 'assets/boxes/Lapis.png',
          blockColor: const Color(0xFF4B5E76),
          oreColor: const Color(0xFF0000FF),
          selected: _isSelectedColor(0, 0, 255),
          onTap: connected ? () => _sendLedColor(0, 0, 255) : null,
        ),
        _OreCubeButton(
          label: 'Emerald',
          subtitle: 'RGB 0,255,0',
          imageAsset: 'assets/boxes/Emerald.png',
          blockColor: const Color(0xFF555F58),
          oreColor: const Color(0xFF00FF00),
          selected: _isSelectedColor(0, 255, 0),
          onTap: connected ? () => _sendLedColor(0, 255, 0) : null,
        ),
      ],
    );
  }
}

class _OreCubeButton extends StatelessWidget {
  const _OreCubeButton({
    required this.label,
    required this.subtitle,
    required this.imageAsset,
    required this.blockColor,
    required this.oreColor,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String subtitle;
  final String imageAsset;
  final Color blockColor;
  final Color oreColor;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bool enabled = onTap != null;
    final Color base = enabled ? blockColor : const Color(0xFF7A7A7A);
    final Color ore = enabled ? oreColor : const Color(0xFFB3B3B3);
    final Color top = Color.alphaBlend(
      Colors.white.withValues(alpha: 0.18),
      base,
    );
    final Color bottom = Color.alphaBlend(
      Colors.black.withValues(alpha: 0.22),
      base,
    );

    final Color borderColor = selected
        ? ore.withValues(alpha: 0.95)
        : Colors.black.withValues(alpha: 0.45);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[top, base, bottom],
            ),
            border: Border.all(color: borderColor, width: selected ? 3 : 2),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.25),
                offset: const Offset(0, 5),
                blurRadius: 10,
              ),
              if (selected)
                BoxShadow(
                  color: ore.withValues(alpha: 0.45),
                  blurRadius: 18,
                  spreadRadius: 1,
                ),
            ],
          ),
          child: Stack(
            children: <Widget>[
              ..._buildOrePixels(ore),
              if (selected)
                const Positioned(
                  top: 8,
                  right: 8,
                  child: Icon(
                    Icons.check_circle,
                    color: Colors.white,
                    size: 18,
                  ),
                ),
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    SizedBox(
                      width: 48,
                      height: 48,
                      child: Image.asset(
                        imageAsset,
                        fit: BoxFit.contain,
                        filterQuality: FilterQuality.none,
                        isAntiAlias: false,
                        errorBuilder:
                            (
                              BuildContext context,
                              Object error,
                              StackTrace? stackTrace,
                            ) => const Icon(
                              Icons.broken_image_outlined,
                              size: 26,
                              color: Colors.white,
                            ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: Color(0xFFE8E8E8),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildOrePixels(Color oreColor) {
    const List<(double, double, double)> specs = <(double, double, double)>[
      (0.18, 0.16, 14),
      (0.63, 0.21, 11),
      (0.29, 0.38, 10),
      (0.72, 0.47, 12),
      (0.17, 0.69, 12),
      (0.55, 0.75, 9),
    ];

    return specs
        .map(
          ((double x, double y, double size) point) => Align(
            alignment: Alignment((point.$1 * 2) - 1, (point.$2 * 2) - 1),
            child: Container(
              width: point.$3,
              height: point.$3,
              decoration: BoxDecoration(
                color: oreColor,
                border: Border.all(
                  color: Colors.black.withValues(alpha: 0.35),
                  width: 1,
                ),
              ),
            ),
          ),
        )
        .toList(growable: false);
  }
}
