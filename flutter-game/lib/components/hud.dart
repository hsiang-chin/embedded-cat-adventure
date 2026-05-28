import 'package:flame/components.dart';
import 'package:flutter/material.dart';

import '../game/mario_game.dart';
import '../services/game_sounds.dart';

class Hud extends Component with HasGameReference<MarioGame> {
  static const double _notifDuration = 2.0;

  late TextComponent _ratText;
  late List<RectangleComponent> _hearts;
  TextComponent? _notifText;
  double _notifTimer = 0;

  final _heartFull = Paint()..color = const Color(0xFFE74C3C);
  final _heartEmpty = Paint()..color = const Color(0xFF555555);

  @override
  Future<void> onLoad() async {
    await super.onLoad();

    // HP hearts (5 squares, top-left)
    _hearts = List.generate(5, (i) {
      final heart = RectangleComponent(
        position: Vector2(12 + i * 22, 12),
        size: Vector2(16, 16),
        paint: _heartFull,
      );
      add(heart);
      return heart;
    });

    // Rat counter (top-right)
    _ratText = TextComponent(
      text: 'Rats: 5',
      position: Vector2(game.size.x - 12, 12),
      anchor: Anchor.topRight,
      textRenderer: TextPaint(
        style: const TextStyle(
          color: Color(0xFFFFFFFF),
          fontSize: 16,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
    add(_ratText);
  }

  @override
  void update(double dt) {
    super.update(dt);
    final gs = game.gameState;

    // Update hearts
    for (var i = 0; i < _hearts.length; i++) {
      _hearts[i].paint = i < gs.catHp ? _heartFull : _heartEmpty;
    }

    // Update rat counter
    _ratText.text = 'Rats: ${gs.ratsAlive}';

    // Show pending notification from game state
    if (gs.pendingNotification != null) {
      _showNotification(gs.pendingNotification!);
      gs.pendingNotification = null;
    }

    // Tick notification timer
    if (_notifTimer > 0) {
      _notifTimer -= dt;
      if (_notifTimer <= 0) {
        _notifText?.removeFromParent();
        _notifText = null;
      }
    }

    // Game Over / Stage Clear → delegate to Flutter overlays
    if (gs.isGameOver && !game.overlays.isActive('gameOver')) {
      GameSounds.play(GameSound.gameOver);
      game.overlays.add('gameOver');
    }
    if (gs.isStageClear && !game.overlays.isActive('stageClear')) {
      GameSounds.play(GameSound.stageClear);
      game.overlays.add('stageClear');
    }
  }

  void _showNotification(String message) {
    _notifText?.removeFromParent();
    _notifText = TextComponent(
      text: message,
      position: Vector2(game.size.x / 2, game.size.y / 2 - 40),
      anchor: Anchor.center,
      textRenderer: TextPaint(
        style: const TextStyle(
          color: Color(0xFFFFFF00),
          fontSize: 24,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
    add(_notifText!);
    _notifTimer = _notifDuration;
  }
}
