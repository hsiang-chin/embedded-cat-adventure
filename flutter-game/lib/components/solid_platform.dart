import 'dart:math';
import 'dart:ui' as ui;

import 'package:flame/collisions.dart';
import 'package:flame/components.dart';
import 'package:flutter/material.dart';

import '../game/mario_game.dart';

/// Invisible ground block (isBrick=false) or visible tiled brick platform
/// (isBrick=true, renders 1x1.png repeated 16×16).
class SolidPlatform extends PositionComponent with HasGameReference<MarioGame> {
  final bool isBrick;
  ui.Image? _tileImage;

  SolidPlatform({
    required Vector2 position,
    required Vector2 size,
    this.isBrick = false,
  }) : super(position: position, size: size);

  @override
  Future<void> onLoad() async {
    await super.onLoad();
    if (isBrick) {
      await game.images.load('tiles/1x1.png');
      _tileImage = game.images.fromCache('tiles/1x1.png');
    }
    add(RectangleHitbox(size: size.clone(), isSolid: true));
  }

  @override
  void render(Canvas canvas) {
    super.render(canvas);
    if (!isBrick || _tileImage == null) return;
    const ts = 16.0;
    final paint = Paint();
    for (var x = 0.0; x < size.x; x += ts) {
      for (var y = 0.0; y < size.y; y += ts) {
        canvas.drawImageRect(
          _tileImage!,
          Rect.fromLTWH(0, 0, ts, ts),
          Rect.fromLTWH(x, y, min(ts, size.x - x), min(ts, size.y - y)),
          paint,
        );
      }
    }
  }
}
