import 'dart:ui';

import 'package:flame/collisions.dart';
import 'package:flame/components.dart';

import '../game/mario_game.dart';
import 'rat.dart';
import 'solid_platform.dart';

class Fireball extends PositionComponent
    with HasGameReference<MarioGame>, CollisionCallbacks {
  static const double _speed = 350.0;
  static const double _radius = 8.0;

  final int direction; // 1 = right, -1 = left

  Fireball({required Vector2 position, required this.direction})
      : super(
          position: position,
          size: Vector2.all(_radius * 2),
          anchor: Anchor.center,
        );

  @override
  Future<void> onLoad() async {
    await super.onLoad();
    add(CircleHitbox(radius: _radius));
  }

  @override
  void render(Canvas canvas) {
    const cx = _radius;
    const cy = _radius;
    // Outer glow
    canvas.drawCircle(
      const Offset(cx, cy),
      _radius * 2.2,
      Paint()
        ..color = const Color(0x66FF6600)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );
    // Core
    canvas.drawCircle(
      const Offset(cx, cy),
      _radius,
      Paint()..color = const Color(0xFFFF8800),
    );
    // Inner highlight
    canvas.drawCircle(
      const Offset(cx, cy),
      _radius * 0.45,
      Paint()..color = const Color(0xFFFFFFAA),
    );
  }

  @override
  void update(double dt) {
    super.update(dt);
    position.x += _speed * direction * dt;
    if (position.x < -60 || position.x > 2510) removeFromParent();
  }

  @override
  void onCollisionStart(
      Set<Vector2> intersectionPoints, PositionComponent other) {
    super.onCollisionStart(intersectionPoints, other);
    if (other is Rat) {
      other.takeHit();
      removeFromParent();
    } else if (other is SolidPlatform) {
      removeFromParent();
    }
  }
}
