import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/esp_device.dart';

class DeviceDiscoveryService {
  static const int discoveryPort = 4210;
  static const String discoveryProtocol = 'mc_box_v1';
  static const int _webSocketPort = 81;

  static const String _discoveryRequestPayload =
      '{"type":"discover_request","protocol":"mc_box_v1"}';
  static const String _legacyDiscoveryRequestPayload = 'MC_BOX_DISCOVER';

  Future<List<EspDevice>> discover({
    Duration timeout = const Duration(seconds: 2),
  }) async {
    final Map<String, EspDevice> found = <String, EspDevice>{};

    await _discoverByUdp(timeout, found);

    // Fallback path for networks where UDP broadcast is filtered.
    if (found.isEmpty) {
      final List<EspDevice> fallback = await _discoverByWebSocketProbe();
      for (final EspDevice device in fallback) {
        final String key = device.chipId.isEmpty ? device.ip : device.chipId;
        found[key] = device;
      }
    }

    final List<EspDevice> devices = found.values.toList()
      ..sort((EspDevice a, EspDevice b) => a.ip.compareTo(b.ip));
    return devices;
  }

  Future<void> _discoverByUdp(
    Duration timeout,
    Map<String, EspDevice> found,
  ) async {
    final RawDatagramSocket socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      0,
    );

    socket.broadcastEnabled = true;

    final Completer<void> timeoutCompleter = Completer<void>();
    final Timer timer = Timer(timeout, () {
      if (!timeoutCompleter.isCompleted) {
        timeoutCompleter.complete();
      }
    });

    final StreamSubscription<RawSocketEvent> subscription = socket.listen((
      RawSocketEvent event,
    ) {
      if (event != RawSocketEvent.read) {
        return;
      }

      Datagram? datagram = socket.receive();
      while (datagram != null) {
        _handleDatagram(datagram, found);
        datagram = socket.receive();
      }
    });

    try {
      final List<InternetAddress> targets = await _buildBroadcastTargets();
      final List<int> jsonPayloadBytes = utf8.encode(_discoveryRequestPayload);
      final List<int> legacyPayloadBytes = utf8.encode(
        _legacyDiscoveryRequestPayload,
      );

      for (int attempt = 0; attempt < 3; attempt++) {
        for (final InternetAddress target in targets) {
          socket.send(jsonPayloadBytes, target, discoveryPort);
          socket.send(legacyPayloadBytes, target, discoveryPort);
        }
        if (attempt < 2) {
          await Future<void>.delayed(const Duration(milliseconds: 120));
        }
      }

      await timeoutCompleter.future;
    } finally {
      timer.cancel();
      await subscription.cancel();
      socket.close();
    }
  }

  void _handleDatagram(Datagram datagram, Map<String, EspDevice> found) {
    final String text = utf8.decode(datagram.data, allowMalformed: true).trim();
    final Map<String, dynamic>? payload = _tryDecodeJsonMap(text);
    if (payload == null) {
      return;
    }

    if (payload['type']?.toString() != 'discover_response') {
      return;
    }

    final String protocol = payload['protocol']?.toString() ?? '';
    if (protocol.isNotEmpty && protocol != discoveryProtocol) {
      return;
    }

    final EspDevice device = EspDevice.fromDiscoveryPayload(
      payload,
      datagram.address.address,
    );
    final String key = device.chipId.isEmpty ? device.ip : device.chipId;
    found[key] = device;
  }

  Future<List<EspDevice>> _discoverByWebSocketProbe() async {
    final List<String> candidates = await _buildProbeCandidates();
    final List<EspDevice> discovered = <EspDevice>[];

    const int batchSize = 24;
    for (int i = 0; i < candidates.length; i += batchSize) {
      final List<String> batch = candidates.skip(i).take(batchSize).toList();
      final List<EspDevice?> results = await Future.wait<EspDevice?>(
        batch.map(_probeSingleHost),
      );

      discovered.addAll(results.whereType<EspDevice>());
      if (discovered.isNotEmpty) {
        break;
      }
    }

    return discovered;
  }

  Future<EspDevice?> _probeSingleHost(String ip) async {
    Socket? probeSocket;
    try {
      probeSocket = await Socket.connect(
        ip,
        _webSocketPort,
        timeout: const Duration(milliseconds: 400),
      );
    } catch (_) {
      return null;
    } finally {
      await probeSocket?.close();
    }

    WebSocket? webSocket;
    StreamSubscription<dynamic>? subscription;
    final Completer<Map<String, dynamic>?> completer =
        Completer<Map<String, dynamic>?>();
    bool helloSeen = false;
    Map<String, dynamic>? wifiStatus;

    try {
      webSocket = await WebSocket.connect(
        'ws://$ip:$_webSocketPort',
      ).timeout(const Duration(milliseconds: 1200));

      subscription = webSocket.listen(
        (dynamic rawMessage) {
          final String text = switch (rawMessage) {
            String value => value,
            List<int> value => utf8.decode(value, allowMalformed: true),
            _ => rawMessage.toString(),
          };

          final Map<String, dynamic>? payload = _tryDecodeJsonMap(text);
          if (payload == null) {
            return;
          }

          final String type = payload['type']?.toString() ?? '';
          final String helloMessage = payload['message']?.toString() ?? '';
          if (type == 'hello' &&
              (helloMessage.contains('MC Box') ||
                  helloMessage.contains('ESP8266'))) {
            helloSeen = true;
          }

          if (type == 'wifi_status') {
            wifiStatus = payload;
          }

          if ((helloSeen || wifiStatus != null) && !completer.isCompleted) {
            completer.complete(wifiStatus);
          }
        },
        onError: (_) {
          if (!completer.isCompleted) {
            completer.complete(null);
          }
        },
        onDone: () {
          if (!completer.isCompleted) {
            completer.complete(wifiStatus);
          }
        },
      );

      webSocket.add('{"action":"wifi_status"}');

      final Map<String, dynamic>? status = await completer.future.timeout(
        const Duration(milliseconds: 1600),
        onTimeout: () => null,
      );

      if (!helloSeen && status == null) {
        return null;
      }

      final Map<String, dynamic> normalizedPayload = <String, dynamic>{
        'ws_port': _webSocketPort,
        'name': 'MC Box',
        'chip_id': '',
        'sta_connected': status?['sta_connected'] ?? false,
        'sta_ip': status?['sta_ip'] ?? '',
        'ap_enabled': status?['ap_enabled'] ?? false,
        'ap_ip': status?['ap_ip'] ?? '',
        'setup_ap_only': status?['setup_ap_only'] ?? false,
      };

      return EspDevice.fromDiscoveryPayload(normalizedPayload, ip);
    } catch (_) {
      return null;
    } finally {
      await subscription?.cancel();
      await webSocket?.close();
    }
  }

  Map<String, dynamic>? _tryDecodeJsonMap(String text) {
    try {
      final dynamic value = jsonDecode(text);
      if (value is Map<String, dynamic>) {
        return value;
      }
      if (value is Map) {
        return value.cast<String, dynamic>();
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<List<InternetAddress>> _buildBroadcastTargets() async {
    final Set<String> targets = <String>{
      '255.255.255.255',
      '192.168.4.255',
      '192.168.1.255',
      '192.168.0.255',
      '10.0.0.255',
      '172.16.0.255',
    };

    final List<NetworkInterface> interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
      includeLinkLocal: false,
    );

    for (final NetworkInterface interface in interfaces) {
      for (final InternetAddress address in interface.addresses) {
        final List<String> octets = address.address.split('.');
        if (octets.length != 4) {
          continue;
        }
        targets.add('${octets[0]}.${octets[1]}.${octets[2]}.255');
      }
    }

    return targets.map(InternetAddress.new).toList(growable: false);
  }

  Future<List<String>> _buildProbeCandidates() async {
    final Set<String> ips = <String>{'192.168.4.1'};
    final List<NetworkInterface> interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
      includeLinkLocal: false,
    );

    final List<_SubnetCandidate> subnetCandidates = <_SubnetCandidate>[];

    for (final NetworkInterface interface in interfaces) {
      for (final InternetAddress address in interface.addresses) {
        final List<String> octets = address.address.split('.');
        if (octets.length != 4) {
          continue;
        }

        final List<int?> numeric = octets
            .map(int.tryParse)
            .toList(growable: false);
        if (numeric.contains(null)) {
          continue;
        }

        final List<int> parts = numeric.cast<int>();
        if (!_isPrivateIpv4(parts)) {
          continue;
        }

        final String subnet = '${parts[0]}.${parts[1]}.${parts[2]}';
        subnetCandidates.add(
          _SubnetCandidate(
            subnet: subnet,
            localHost: parts[3],
            score: _calculateInterfaceScore(interface.name),
          ),
        );
      }
    }

    subnetCandidates.sort((_SubnetCandidate a, _SubnetCandidate b) {
      final int scoreCompare = b.score.compareTo(a.score);
      if (scoreCompare != 0) {
        return scoreCompare;
      }
      return a.subnet.compareTo(b.subnet);
    });

    final Set<String> visitedSubnets = <String>{};
    const int maxSubnetsToProbe = 6;
    for (final _SubnetCandidate candidate in subnetCandidates) {
      if (visitedSubnets.length >= maxSubnetsToProbe) {
        break;
      }
      if (!visitedSubnets.add(candidate.subnet)) {
        continue;
      }

      for (final int host in _priorityHosts) {
        if (host == candidate.localHost) {
          continue;
        }
        ips.add('${candidate.subnet}.$host');
      }

      for (int host = 1; host <= 254; host++) {
        if (host == candidate.localHost || _priorityHosts.contains(host)) {
          continue;
        }
        ips.add('${candidate.subnet}.$host');
      }
    }

    return ips.toList(growable: false);
  }

  bool _isPrivateIpv4(List<int> parts) {
    if (parts[0] == 10) {
      return true;
    }

    if (parts[0] == 172 && parts[1] >= 16 && parts[1] <= 31) {
      return true;
    }

    if (parts[0] == 192 && parts[1] == 168) {
      return true;
    }

    return false;
  }

  int _calculateInterfaceScore(String rawName) {
    final String name = rawName.toLowerCase();
    int score = 0;

    if (name.contains('wi-fi') ||
        name.contains('wifi') ||
        name.contains('wlan') ||
        name.contains('wireless')) {
      score += 100;
    }

    if (name.contains('ethernet') || name.contains('local area')) {
      score += 40;
    }

    if (name.contains('vethernet') ||
        name.contains('virtual') ||
        name.contains('vmware') ||
        name.contains('hyper-v') ||
        name.contains('docker') ||
        name.contains('tailscale') ||
        name.contains('hamachi') ||
        name.contains('zerotier') ||
        name.contains('vpn') ||
        name.contains('tun') ||
        name.contains('tap') ||
        name.contains('wg')) {
      score -= 80;
    }

    return score;
  }

  static const List<int> _priorityHosts = <int>[
    1,
    4,
    8,
    10,
    20,
    50,
    88,
    100,
    101,
    111,
    150,
    200,
    201,
    250,
  ];
}

class _SubnetCandidate {
  const _SubnetCandidate({
    required this.subnet,
    required this.localHost,
    required this.score,
  });

  final String subnet;
  final int localHost;
  final int score;
}
