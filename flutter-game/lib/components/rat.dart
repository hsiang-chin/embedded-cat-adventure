import 'dart:ui';

import 'package:flame/collisions.dart';
import 'package:flame/components.dart';

import '../game/mario_game.dart';
import '../services/game_sounds.dart';
import 'player.dart';
import 'solid_platform.dart';

class Rat extends SpriteAnimationComponent
    with HasGameReference<MarioGame>, CollisionCallbacks {
  final bool isBoss;
  late final int _maxHp;
  late int _hp;
  late final double _speed;
  final double _patrolLeft;
  final double _patrolRight;
  int _dir = 1;
  bool _isFlipped = false;

  late final List<SolidPlatform> _platforms;

  Rat({
    required double spawnX,
    required double spawnY,
    double patrolRange = 80.0,
    this.isBoss = false,
  })  : _patrolLeft = spawnX - patrolRange,
        _patrolRight = spawnX + patrolRange,
        super(
          // Boss is 3× the normal size (56×38 → 168×114)
          position: Vector2(spawnX, spawnY),
          size: isBoss ? Vector2(168, 114) : Vector2(56, 38),
          anchor: Anchor.bottomLeft,
        ) {
    _maxHp = isBoss ? 16 : 6;
    _hp = _maxHp;
    _speed = isBoss ? 38.0 : 60.0;
  }

  @override
  Future<void> onLoad() async {
    await super.onLoad();

    final frameNames = [
      'rat/rat8.png', 'rat/rat6.png', 'rat/rat4.png', 'rat/rat7.png',
      'rat/rat5.png', 'rat/rat3.png', 'rat/rat2.png', 'rat/rat1.png',
    ];
    await game.images.loadAll(frameNames.map((n) => 'tiles/$n').toList());
    final frames = frameNames
        .map((n) => SpriteAnimationFrame(
              Sprite(game.images.fromCache('tiles/$n')), 0.1))
        .toList();
    animation = SpriteAnimation(frames);

    add(RectangleHitbox(size: size.clone()));

    _platforms = game.world.children.whereType<SolidPlatform>().toList();
  }

  bool _hasGroundAhead() {
    final frontX = _dir > 0 ? position.x + size.x + 4 : position.x - 4;
    final probeY = position.y + 4;
    return _platforms.any((p) =>
        frontX >= p.position.x &&
        frontX <= p.position.x + p.size.x &&
        probeY >= p.position.y &&
        probeY <= p.position.y + p.size.y);
  }

  void _flip() {
    flipHorizontally();
    _isFlipped = !_isFlipped;
  }

  void takeHit() {
    // Potion = halve max HP as damage; otherwise deal 1 point.
    final dmg = game.gameState.isPotionActive ? 2 : 1;
    _hp = (_hp - dmg).clamp(0, _maxHp);
    if (_hp <= 0) {
      GameSounds.play(GameSound.ratDead);
      game.gameState.onRatDefeated();
      removeFromParent();
    } else {
      GameSounds.play(GameSound.ratHit);
    }
  }

  @override
  void update(double dt) {
    super.update(dt);
    if (game.gameState.isGameOver || game.gameState.isStageClear) return;

    position.x += _speed * _dir * dt;

    final atRight = position.x >= _patrolRight;
    final atLeft = position.x <= _patrolLeft;
    final noGround = !_hasGroundAhead();

    if (_dir == 1 && (atRight || noGround)) {
      _dir = -1;
      _flip();
    } else if (_dir == -1 && (atLeft || noGround)) {
      _dir = 1;
      _flip();
    }
  }

  @override
  void render(Canvas canvas) {
    super.render(canvas);

    const barH = 5.0;
    final barW = size.x;
    final barY = -size.y - 10.0;
    final hpW = barW * (_hp / _maxHp).clamp(0.0, 1.0);

    canvas.save();
    if (_isFlipped) {
      canvas.scale(-1, 1);
      canvas.translate(-barW, 0);
    }
    canvas.drawRect(
      Rect.fromLTWH(0, barY, barW, barH),
      Paint()..color = const Color(0xFF555555),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, barY, hpW, barH),
      Paint()
        ..color = _hp > _maxHp ~/ 2
            ? const Color(0xFF44EE44)
            : const Color(0xFFFF4444),
    );
    // Boss: draw "BOSS" label above HP bar using dart:ui Paragraph
    if (isBoss) {
      final pb = ParagraphBuilder(ParagraphStyle(
        textDirection: TextDirection.ltr,
        fontSize: 12,
      ))
        ..pushStyle(TextStyle(color: const Color(0xFFFFDD00)))
        ..addText('BOSS');
      final para = pb.build()
        ..layout(const ParagraphConstraints(width: 200));
      canvas.drawParagraph(
        para,
        Offset(barW / 2 - para.longestLine / 2, barY - 17),
      );
    }
    canvas.restore();
  }

  @override
  void onCollisionStart(
      Set<Vector2> intersectionPoints, PositionComponent other) {
    super.onCollisionStart(intersectionPoints, other);
    if (other is Player && !other.isInvincible) {
      game.gameState.onCatHit();
      other.triggerInvincibility();
    }
  }
}
