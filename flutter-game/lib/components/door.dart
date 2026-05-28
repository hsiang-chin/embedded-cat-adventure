import 'package:flame/collisions.dart';
import 'package:flame/components.dart';

import '../game/mario_game.dart';
import 'player.dart';

class Door extends SpriteComponent
    with HasGameReference<MarioGame>, CollisionCallbacks {
  Door({required Vector2 position})
      : super(
          size: Vector2(50, 54),
          anchor: Anchor.bottomLeft,
          position: position,
        );

  @override
  Future<void> onLoad() async {
    await super.onLoad();
    opacity = 0.0;
    await game.images.load('tiles/door.png');
    sprite = Sprite(game.images.fromCache('tiles/door.png'));
    add(RectangleHitbox(size: size.clone()));
  }

  @override
  void update(double dt) {
    super.update(dt);
    if (game.gameState.ratsAlive == 0) opacity = 1.0;
  }

  @override
  void onCollisionStart(
      Set<Vector2> intersectionPoints, PositionComponent other) {
    super.onCollisionStart(intersectionPoints, other);
    if (other is Player && game.gameState.ratsAlive == 0) {
      game.gameState.isStageClear = true;
    }
  }
}
