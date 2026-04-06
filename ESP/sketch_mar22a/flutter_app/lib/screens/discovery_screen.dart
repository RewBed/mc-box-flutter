import 'package:flutter/material.dart';

import '../models/esp_device.dart';
import '../services/device_discovery_service.dart';
import 'device_screen.dart';

class DiscoveryScreen extends StatefulWidget {
  const DiscoveryScreen({super.key, this.autoDiscover = true});

  final bool autoDiscover;

  @override
  State<DiscoveryScreen> createState() => _DiscoveryScreenState();
}

class _DiscoveryScreenState extends State<DiscoveryScreen> {
  final DeviceDiscoveryService _discoveryService = DeviceDiscoveryService();
  final TextEditingController _manualIpController = TextEditingController();

  List<EspDevice> _devices = <EspDevice>[];
  bool _isScanning = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    if (widget.autoDiscover) {
      _discover();
    }
  }

  @override
  void dispose() {
    _manualIpController.dispose();
    super.dispose();
  }

  Future<void> _discover() async {
    if (_isScanning) {
      return;
    }

    setState(() {
      _isScanning = true;
      _errorText = null;
    });

    try {
      final List<EspDevice> discovered = await _discoveryService.discover();
      if (!mounted) {
        return;
      }
      setState(() {
        _devices = discovered;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _errorText = 'Discovery failed: $error';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isScanning = false;
        });
      }
    }
  }

  Future<void> _openManualConnectDialog() async {
    _manualIpController.text = '';
    final bool? shouldConnect = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Manual Connection'),
          content: TextField(
            controller: _manualIpController,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              labelText: 'IP address',
              hintText: '192.168.4.1',
            ),
            keyboardType: TextInputType.number,
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Connect'),
            ),
          ],
        );
      },
    );

    if (shouldConnect != true || !mounted) {
      return;
    }

    final String ip = _manualIpController.text.trim();
    if (ip.isEmpty) {
      return;
    }

    final EspDevice manualDevice = EspDevice(
      ip: ip,
      wsPort: 81,
      name: 'MC Box',
      chipId: '',
      staConnected: false,
      apEnabled: false,
      setupApOnly: false,
      staIp: '',
      apIp: '',
      discoveredAt: DateTime.now(),
    );

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => DeviceScreen(device: manualDevice),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('MC Box Devices'),
        actions: <Widget>[
          IconButton(
            onPressed: _isScanning ? null : _openManualConnectDialog,
            icon: const Icon(Icons.add_link),
            tooltip: 'Manual connect',
          ),
          IconButton(
            onPressed: _isScanning ? null : _discover,
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _discover,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(12),
          children: <Widget>[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: <Widget>[
                    Icon(
                      _isScanning ? Icons.radar : Icons.wifi_tethering,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _isScanning
                            ? 'Scanning local network for MC Box devices...'
                            : 'Found ${_devices.length} device(s)',
                      ),
                    ),
                    if (_isScanning)
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                  ],
                ),
              ),
            ),
            if (_errorText != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Card(
                  color: Theme.of(context).colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      _errorText!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                ),
              ),
            if (_devices.isEmpty && !_isScanning && _errorText == null)
              const Padding(
                padding: EdgeInsets.only(top: 24),
                child: Center(
                  child: Text('No devices found yet. Pull down to scan again.'),
                ),
              ),
            ..._devices.map(_buildDeviceCard),
          ],
        ),
      ),
    );
  }

  Widget _buildDeviceCard(EspDevice device) {
    final String mode = device.setupApOnly
        ? 'Setup AP only'
        : (device.staConnected ? 'STA connected' : 'AP/Unknown');

    return Card(
      margin: const EdgeInsets.only(top: 10),
      child: ListTile(
        leading: const Icon(Icons.memory_outlined),
        title: Text(device.name),
        subtitle: Text(
          '${device.ip}:${device.wsPort}\n$mode'
          '${device.chipId.isNotEmpty ? '\nChip: ${device.chipId}' : ''}',
        ),
        isThreeLine: true,
        trailing: const Icon(Icons.chevron_right),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (BuildContext context) => DeviceScreen(device: device),
            ),
          );
        },
      ),
    );
  }
}
