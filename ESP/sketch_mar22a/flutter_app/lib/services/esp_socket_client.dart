import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

enum SocketConnectionState { disconnected, connecting, connected }

class EspSocketClient {
  EspSocketClient({required this.host, this.port = 81});

  final String host;
  final int port;

  final ValueNotifier<SocketConnectionState> connectionState =
      ValueNotifier<SocketConnectionState>(SocketConnectionState.disconnected);
  final StreamController<Map<String, dynamic>> _messagesController =
      StreamController<Map<String, dynamic>>.broadcast();

  WebSocket? _socket;
  StreamSubscription<dynamic>? _socketSubscription;

  Stream<Map<String, dynamic>> get messages => _messagesController.stream;
  bool get isConnected =>
      connectionState.value == SocketConnectionState.connected;

  Future<void> connect() async {
    if (connectionState.value == SocketConnectionState.connected ||
        connectionState.value == SocketConnectionState.connecting) {
      return;
    }

    connectionState.value = SocketConnectionState.connecting;

    try {
      _socket = await WebSocket.connect('ws://$host:$port');
      _socket!.pingInterval = const Duration(seconds: 20);

      _socketSubscription = _socket!.listen(
        _handleIncomingMessage,
        onDone: _handleSocketDone,
        onError: _handleSocketError,
        cancelOnError: false,
      );

      connectionState.value = SocketConnectionState.connected;
    } catch (error) {
      connectionState.value = SocketConnectionState.disconnected;
      rethrow;
    }
  }

  void sendAction(
    String action, [
    Map<String, dynamic> payload = const <String, dynamic>{},
  ]) {
    final Map<String, dynamic> data = <String, dynamic>{
      'action': action,
      ...payload,
    };
    sendJson(data);
  }

  void sendJson(Map<String, dynamic> payload) {
    if (_socket == null || _socket!.readyState != WebSocket.open) {
      return;
    }
    _socket!.add(jsonEncode(payload));
  }

  void sendText(String payload) {
    if (_socket == null || _socket!.readyState != WebSocket.open) {
      return;
    }
    _socket!.add(payload);
  }

  Future<void> disconnect() async {
    await _socketSubscription?.cancel();
    _socketSubscription = null;

    if (_socket != null) {
      await _socket!.close();
      _socket = null;
    }

    connectionState.value = SocketConnectionState.disconnected;
  }

  Future<void> dispose() async {
    await disconnect();
    await _messagesController.close();
    connectionState.dispose();
  }

  void _handleIncomingMessage(dynamic rawMessage) {
    final String text = switch (rawMessage) {
      String value => value,
      List<int> value => utf8.decode(value, allowMalformed: true),
      _ => rawMessage.toString(),
    };

    Map<String, dynamic> message = <String, dynamic>{
      'type': 'raw_text',
      'raw': text,
    };

    try {
      final dynamic parsed = jsonDecode(text);
      if (parsed is Map<String, dynamic>) {
        message = parsed;
      } else if (parsed is Map) {
        message = parsed.cast<String, dynamic>();
      }
    } catch (_) {
      // Keep raw_text message when payload is not JSON.
    }

    _messagesController.add(message);
  }

  void _handleSocketDone() {
    connectionState.value = SocketConnectionState.disconnected;
  }

  void _handleSocketError(Object error, StackTrace stackTrace) {
    connectionState.value = SocketConnectionState.disconnected;
  }
}
