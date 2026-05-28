import 'package:flame/game.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../components/hud.dart';
import '../services/game_sounds.dart';
import '../services/websocket_server.dart';
import 'game_state.dart';
import 'input_controller.dart';
import 'world/mario_world.dart';

class MarioGame extends FlameGame<MarioWorld> {
  final InputState inputState = InputState();
  final GameState gameState = GameState();
  WebSocketServer? _wsServer;
  WebSocketServer? get wsServer => _wsServer;

  MarioGame() : super(world: MarioWorld());

  @override
  Future<void> onLoad() async {
    images.prefix = 'assets/';
    await super.onLoad();

    GameSounds.init();
    camera.viewport.add(Hud());

    if (!kIsWeb) {
      _wsServer = WebSocketServer(inputState);
      await _wsServer!.start();
    }

    // Show main menu and pause until player taps Start.
    pauseEngine();
    overlays.add('mainMenu');
  }

  @override
  void onGameResize(Vector2 size) {
    super.onGameResize(size);
    // Scale so map height (432 px) exactly fills screen height.
    camera.viewfinder.zoom = size.y / 432;
  }

  @override
  void update(double dt) {
    super.update(dt);
    _clampCamera();
  }

  static const double _mapW = 2448;
  static const double _mapH = 432;

  void _clampCamera() {
    final zoom = camera.viewfinder.zoom;
    if (zoom <= 0) return;

    final halfVis = size.x / zoom / 2;
    // Fall back to halfVis when player hasn't loaded yet.
    final playerX = world.player?.position.x ?? halfVis;
    final camX = halfVis >= _mapW / 2
        ? _mapW / 2
        : playerX.clamp(halfVis, _mapW - halfVis);

    // Must assign via setter — position getter returns a computed copy (-transform.offset).
    camera.viewfinder.position = Vector2(camX, _mapH / 2);
  }

  void startGame() {
    overlays.remove('mainMenu');
    resumeEngine();
  }

  void restartGame() {
    overlays.remove('gameOver');
    overlays.remove('stageClear');
    gameState.reset();
    world.reset();
  }

  void backToMenu() {
    overlays.remove('gameOver');
    overlays.remove('stageClear');
    gameState.reset();
    world.reset();
    pauseEngine();
    overlays.add('mainMenu');
  }

  @override
  void onRemove() {
    _wsServer?.stop();
    super.onRemove();
  }

  @override
  Color backgroundColor() => const Color(0xFF5C94FC);
}
