class EspDevice {
  const EspDevice({
    required this.ip,
    required this.wsPort,
    required this.name,
    required this.chipId,
    required this.staConnected,
    required this.apEnabled,
    required this.setupApOnly,
    required this.staIp,
    required this.apIp,
    required this.discoveredAt,
  });

  final String ip;
  final int wsPort;
  final String name;
  final String chipId;
  final bool staConnected;
  final bool apEnabled;
  final bool setupApOnly;
  final String staIp;
  final String apIp;
  final DateTime discoveredAt;

  Uri get wsUri => Uri.parse('ws://$ip:$wsPort');

  factory EspDevice.fromDiscoveryPayload(
    Map<String, dynamic> payload,
    String sourceIp,
  ) {
    final dynamic wsPortRaw = payload['ws_port'];
    final int wsPort = switch (wsPortRaw) {
      int value => value,
      String value => int.tryParse(value) ?? 81,
      _ => 81,
    };

    final String staIp = _asString(payload['sta_ip']);
    final String apIp = _asString(payload['ap_ip']);
    final String parsedName = _asString(payload['name']);

    return EspDevice(
      ip: sourceIp,
      wsPort: wsPort,
      name: parsedName.isEmpty ? 'MC Box' : parsedName,
      chipId: _asString(payload['chip_id']),
      staConnected: _asBool(payload['sta_connected']),
      apEnabled: _asBool(payload['ap_enabled']),
      setupApOnly: _asBool(payload['setup_ap_only']),
      staIp: staIp,
      apIp: apIp,
      discoveredAt: DateTime.now(),
    );
  }

  EspDevice copyWith({
    String? ip,
    int? wsPort,
    String? name,
    String? chipId,
    bool? staConnected,
    bool? apEnabled,
    bool? setupApOnly,
    String? staIp,
    String? apIp,
    DateTime? discoveredAt,
  }) {
    return EspDevice(
      ip: ip ?? this.ip,
      wsPort: wsPort ?? this.wsPort,
      name: name ?? this.name,
      chipId: chipId ?? this.chipId,
      staConnected: staConnected ?? this.staConnected,
      apEnabled: apEnabled ?? this.apEnabled,
      setupApOnly: setupApOnly ?? this.setupApOnly,
      staIp: staIp ?? this.staIp,
      apIp: apIp ?? this.apIp,
      discoveredAt: discoveredAt ?? this.discoveredAt,
    );
  }

  static bool _asBool(dynamic value) {
    return switch (value) {
      bool v => v,
      String v => v.toLowerCase() == 'true',
      num v => v != 0,
      _ => false,
    };
  }

  static String _asString(dynamic value) {
    return value?.toString() ?? '';
  }
}
