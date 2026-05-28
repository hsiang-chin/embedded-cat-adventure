import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../game/input_controller.dart';

class WebSocketServer {
  static const int port = 8080;

  HttpServer? _server;
  final List<WebSocket> _clients = [];
  final Map<WebSocket, String> _wsDevice = {};
  final InputState inputState;

  WebSocketServer(this.inputState);

  int get clientCount => _clients.length;
  bool get esp32sConnected => _wsDevice.values.contains('esp32s');
  bool get esp32camConnected => _wsDevice.values.contains('esp32cam');

  static Future<String> getLocalIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      );
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback) return addr.address;
        }
      }
    } catch (_) {}
    return '無法取得';
  }

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.anyIPv4, port);
    _log('WebSocket server listening on port $port');

    _server!.listen((HttpRequest request) async {
      if (!WebSocketTransformer.isUpgradeRequest(request)) {
        request.response
          ..statusCode = HttpStatus.badRequest
          ..close();
        return;
      }

      final ws = await WebSocketTransformer.upgrade(request);
      _clients.add(ws);
      _log('Client connected (${_clients.length} total)');

      ws.listen(
        (data) => _handleMessage(data as String, ws),
        onDone: () {
          _wsDevice.remove(ws);
          _clients.remove(ws);
          _log('Client disconnected (${_clients.length} remaining)');
        },
        onError: (_) {
          _wsDevice.remove(ws);
          _clients.remove(ws);
        },
        cancelOnError: true,
      );
    });
  }

  void _handleMessage(String data, WebSocket ws) {
    try {
      final Map<String, dynamic> msg = jsonDecode(data);
      final device = msg['device'] as String?;
      if (device != null) _wsDevice[ws] = device;

      if (device == 'esp32s') {
        inputState.joystickX = (msg['joystick_x'] as num?)?.toDouble() ?? 0;
        inputState.joystickY = (msg['joystick_y'] as num?)?.toDouble() ?? 0;
        inputState.jump = (msg['button_jump'] as bool?) ?? false;
        inputState.crouch = (msg['button_crouch'] as bool?) ?? false;
        inputState.accelX = (msg['accel_x'] as num?)?.toDouble() ?? 0;
      } else if (device == 'esp32cam') {
        inputState.attack = (msg['gesture'] as String?) == 'attack';
      }
    } catch (_) {}
  }

  Future<void> stop() async {
    for (final ws in _clients) {
      await ws.close();
    }
    _clients.clear();
    _wsDevice.clear();
    await _server?.close();
    _server = null;
  }

  void _log(String msg) {
    // ignore: avoid_print
    print('[WS] $msg');
  }
}
