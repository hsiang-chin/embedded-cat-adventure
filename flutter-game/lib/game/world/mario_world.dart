import 'package:flame/cache.dart';
import 'package:flame/components.dart';
import 'package:flame_tiled/flame_tiled.dart';

import '../../components/door.dart';
import '../../components/fireball.dart';
import '../../components/player.dart';
import '../../components/potion.dart';
import '../../components/rat.dart';
import '../../components/solid_platform.dart';
import '../mario_game.dart';

class MarioWorld extends World
    with HasCollisionDetection, HasGameReference<MarioGame> {
  Player? player;

  @override
  Future<void> onLoad() async {
    await super.onLoad();

    final tiledImages = Images()..prefix = 'assets/tiles/';
    final tiledMap = await TiledComponent.load(
      'map.tmx',
      Vector2.all(16),
      images: tiledImages,
    );
    add(tiledMap);

    // Solid platforms from obj1: gid>0 = brick (renders 1x1.png tiled),
    // gid==0 = ground floor (invisible hitbox only).
    final floorLayer = tiledMap.tileMap.getLayer<ObjectGroup>('obj1');
    if (floorLayer != null) {
      for (final obj in floorLayer.objects) {
        await add(SolidPlatform(
          position: Vector2(obj.x, obj.y),
          size: Vector2(obj.width, obj.height),
          isBrick: (obj.gid ?? 0) > 0,
        ));
      }
    }

    // Spawn objects from obj2
    var spawnPos = Vector2(34.67, 377.0);
    final objLayer = tiledMap.tileMap.getLayer<ObjectGroup>('obj2');
    if (objLayer != null) {
      for (final obj in objLayer.objects) {
        if (obj.name == 'cat') {
          spawnPos = Vector2(obj.x, obj.y);
        } else if (obj.name.startsWith('rat')) {
          await add(Rat(
            spawnX: obj.x,
            spawnY: obj.y,
            isBoss: obj.name == 'rat5',
          ));
        } else if (obj.name.startsWith('potion')) {
          await add(Potion(position: Vector2(obj.x, obj.y), isHeal: obj.name == 'potion2'));
        } else if (obj.gid == 28) {
          // door object (unnamed, gid=28 → door.tsx firstgid=28)
          await add(Door(position: Vector2(obj.x, obj.y)));
        }
      }
    }

    final p = Player()..position = spawnPos;
    player = p;
    await add(p);
    // Camera is driven manually in MarioGame._clampCamera — no follow() needed.
  }

  void reset() {
    // Remove all dynamic entities; keep TiledComponent and SolidPlatforms.
    removeAll([
      ...children.whereType<Rat>(),
      ...children.whereType<Potion>(),
      ...children.whereType<Door>(),
      ...children.whereType<Player>(),
      ...children.whereType<Fireball>(),
    ]);
    player = null;

    // Re-spawn from the already-loaded tile map.
    final tiledMap = children.whereType<TiledComponent>().first;
    var spawnPos = Vector2(34.67, 377.0);
    final objLayer = tiledMap.tileMap.getLayer<ObjectGroup>('obj2');
    if (objLayer != null) {
      for (final obj in objLayer.objects) {
        if (obj.name == 'cat') {
          spawnPos = Vector2(obj.x, obj.y);
        } else if (obj.name.startsWith('rat')) {
          add(Rat(spawnX: obj.x, spawnY: obj.y, isBoss: obj.name == 'rat5'));
        } else if (obj.name.startsWith('potion')) {
          add(Potion(position: Vector2(obj.x, obj.y), isHeal: obj.name == 'potion2'));
        } else if (obj.gid == 28) {
          add(Door(position: Vector2(obj.x, obj.y)));
        }
      }
    }

    final p = Player()..position = spawnPos;
    player = p;
    add(p);
  }
}
