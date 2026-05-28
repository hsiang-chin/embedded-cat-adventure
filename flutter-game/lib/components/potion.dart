import 'package:flame/collisions.dart';
import 'package:flame/components.dart';

import '../game/mario_game.dart';
import '../services/game_sounds.dart';
import 'player.dart';

class Potion extends SpriteComponent
    with HasGameReference<MarioGame>, CollisionCallbacks {
  final bool isHeal;

  Potion({required Vector2 position, this.isHeal = false})
      : super(
          size: Vector2(32, 32),
          anchor: Anchor.bottomLeft,
          position: position,
        );

  @override
  Future<void> onLoad() async {
    await super.onLoad();
    await game.images.load('tiles/Potion.png');
    sprite = Sprite(game.images.fromCache('tiles/Potion.png'));
    add(RectangleHitbox(size: size.clone()));
  }

  @override
  void onCollisionStart(
      Set<Vector2> intersectionPoints, PositionComponent other) {
    super.onCollisionStart(intersectionPoints, other);
    if (other is Player) {
      if (isHeal) {
        game.gameState.onHealPotionCollected();
      } else {
        game.gameState.onPotionCollected();
      }
      GameSounds.play(GameSound.potionCollect);
      removeFromParent();
    }
  }
}
