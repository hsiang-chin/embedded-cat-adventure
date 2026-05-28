import 'package:flame/collisions.dart';
import 'package:flame/components.dart';

import '../game/input_controller.dart';
import '../game/mario_game.dart';
import '../services/game_sounds.dart';
import 'fireball.dart';
import 'solid_platform.dart';

class Player extends SpriteAnimationComponent
    with HasGameReference<MarioGame>, CollisionCallbacks {
  static const double _speed = 200.0;
  static const double _jumpVelocity = -520.0;
  static const double _gravity = 1200.0;
  // Reduced dead zone: 30/255 = ~12%, was 100/255 = 39%
  static const double _joystickDeadZone = 30.0;
  static const double _accelAttackThreshold = 1.5;
  static const double _attackCooldown = 0.5;
  static const double _invincibleDuration = 1.5;
  static const double _flashInterval = 0.1;
  // Cap dt to prevent physics explosion on first frame after menu resume
  static const double _maxDt = 1.0 / 30.0;

  final Vector2 velocity = Vector2.zero();
  bool _isOnGround = false;
  final _groundSet = <SolidPlatform>{};
  bool _isCrouching = false;
  bool _isAttacking = false;
  bool _invincible = false;
  bool _facingRight = true;
  double _attackTimer = 0;
  double _invincibleTimer = 0;
  double _flashTimer = 0;

  bool get isInvincible => _invincible;

  Player() : super(size: Vector2(54, 39), anchor: Anchor.bottomCenter);

  InputState get _input => game.inputState;

  @override
  Future<void> onLoad() async {
    await super.onLoad();

    final frameNames = [
      'tiles/cat/data/002.png',
      'tiles/cat/data/003.png',
      'tiles/cat/data/004.png',
      'tiles/cat/data/005.png',
      'tiles/cat/data/006.png',
      'tiles/cat/data/007.png',
      'tiles/cat/data/000.png',
      'tiles/cat/data/001.png',
    ];
    await game.images.loadAll(frameNames);
    final frames = frameNames
        .map((n) => SpriteAnimationFrame(
              Sprite(game.images.fromCache(n)),
              0.15,
            ))
        .toList();
    animation = SpriteAnimation(frames);

    add(RectangleHitbox(size: size.clone()));
  }

  void triggerInvincibility() {
    _invincible = true;
    _invincibleTimer = _invincibleDuration;
    GameSounds.play(GameSound.catHit);
  }

  void _startAttack() {
    if (_isAttacking) return;
    _isAttacking = true;
    _attackTimer = _attackCooldown;
    final dir = _facingRight ? 1 : -1;
    final spawnX = position.x + dir * (size.x / 2 + 4);
    final spawnY = position.y - size.y / 2;
    game.world.add(Fireball(
      position: Vector2(spawnX, spawnY),
      direction: dir,
    ));
  }

  @override
  void update(double dt) {
    // Cap dt: after resumeEngine() the first frame can have accumulated time
    // from the entire pause duration, which sends the player through the floor.
    final safeDt = dt.clamp(0.0, _maxDt);
    super.update(safeDt);
    if (game.gameState.isGameOver || game.gameState.isStageClear) return;

    // Horizontal movement — re-normalize after dead zone
    final raw = _input.joystickY;
    final absRaw = raw.abs();
    final vx = absRaw > _joystickDeadZone
        ? raw.sign *
            ((absRaw - _joystickDeadZone) / (255.0 - _joystickDeadZone)) *
            _speed
        : 0.0;
    velocity.x = vx;
    if (vx > 0 && !_facingRight) {
      _facingRight = true;
      flipHorizontally();
    } else if (vx < 0 && _facingRight) {
      _facingRight = false;
      flipHorizontally();
    }

    // Attack trigger
    if (_input.accelX.abs() > _accelAttackThreshold || _input.attack) {
      _startAttack();
    }

    // Attack cooldown tick
    if (_isAttacking) {
      _attackTimer -= safeDt;
      if (_attackTimer <= 0) _isAttacking = false;
    }

    // Jump
    if (_input.jump && _isOnGround) {
      velocity.y = _jumpVelocity;
      _isOnGround = false;
      GameSounds.play(GameSound.jump);
    }

    // Crouch
    if (_input.crouch != _isCrouching) _setCrouch(_input.crouch);

    // Gravity
    if (!_isOnGround) velocity.y += _gravity * safeDt;

    position += velocity * safeDt;
    position.x = position.x.clamp(size.x / 2, 2448 - size.x / 2);

    // Fall into gap → Game Over
    if (position.y > 480) {
      game.gameState.isGameOver = true;
    }

    // Invincibility flicker
    if (_invincible) {
      _invincibleTimer -= safeDt;
      _flashTimer -= safeDt;
      if (_flashTimer <= 0) {
        opacity = opacity == 1.0 ? 0.3 : 1.0;
        _flashTimer = _flashInterval;
      }
      if (_invincibleTimer <= 0) {
        _invincible = false;
        opacity = 1.0;
      }
    }

    _input.reset();
  }

  void _setCrouch(bool crouch) {
    _isCrouching = crouch;
    size.y = crouch ? 28.0 : 39.0;
  }

  @override
  void onCollision(Set<Vector2> intersectionPoints, PositionComponent other) {
    super.onCollision(intersectionPoints, other);
    if (other is SolidPlatform) {
      // position.y = bottom of player (Anchor.bottomCenter)
      // other.position.y = top edge of platform
      final platformTop = other.position.y;
      if ((position.y - platformTop).abs() < 8) {
        if (velocity.y > 0) {
          velocity.y = 0;
          position.y = platformTop;
        }
        _isOnGround = true;
        _groundSet.add(other);
      } else if (velocity.y < 0) {
        velocity.y = 0;
      }
    }
  }

  @override
  void onCollisionEnd(PositionComponent other) {
    super.onCollisionEnd(other);
    if (other is SolidPlatform) {
      _groundSet.remove(other);
      if (_groundSet.isEmpty) _isOnGround = false;
    }
  }
}
