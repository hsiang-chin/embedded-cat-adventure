import 'dart:async';

import 'package:flame/game.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'game/mario_game.dart';
import 'services/websocket_server.dart';

// Joystick threshold and navigation cooldown (ms)
const double _kJoyThreshold = 80.0;
const int _kNavCooldownMs = 300;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  final game = MarioGame();
  runApp(GameWidget(
    game: game,
    overlayBuilderMap: {
      'mainMenu': (_, g) => _MainMenuOverlay(game: g as MarioGame),
      'gameOver': (_, g) => _EndOverlay(
            game: g as MarioGame,
            label: 'GAME OVER',
            labelColor: const Color(0xFFFF4444),
            buttonText: '重新開始',
          ),
      'stageClear': (_, g) => _EndOverlay(
            game: g as MarioGame,
            label: 'STAGE CLEAR!',
            labelColor: const Color(0xFF44FF88),
            buttonText: '再玩一次',
          ),
    },
  ));
}

// ─── 主選單 ───────────────────────────────────────────────────────────────────

class _MainMenuOverlay extends StatefulWidget {
  final MarioGame game;
  const _MainMenuOverlay({required this.game});
  @override
  State<_MainMenuOverlay> createState() => _MainMenuOverlayState();
}

class _MainMenuOverlayState extends State<_MainMenuOverlay> {
  bool _showSettings = false;
  Timer? _timer;
  String _ip = '取得中...';

  // Controller navigation
  int _selectedIndex = 0;
  double _prevJoyY = 0;
  bool _prevJump = false;
  bool _prevCrouch = false;
  DateTime _lastNav = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _loadIp();
    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) => _tick());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _loadIp() async {
    if (kIsWeb) {
      if (mounted) setState(() => _ip = 'Web 模式');
      return;
    }
    final ip = await WebSocketServer.getLocalIp();
    if (mounted) setState(() => _ip = ip);
  }

  void _tick() {
    if (!mounted) return;

    // Always refresh UI (connection status, etc.)
    // Only process controller input on native platforms with controller connected
    if (!kIsWeb) {
      final ws = widget.game.wsServer;
      if (ws != null && ws.esp32sConnected) {
        final input = widget.game.inputState;
        final now = DateTime.now();
        final joyY = input.joystickY;
        final jump = input.jump;
        final crouch = input.crouch;

        // Joystick up/down navigation with cooldown
        final canNav =
            now.difference(_lastNav).inMilliseconds > _kNavCooldownMs;
        if (canNav && !_showSettings) {
          if (joyY > _kJoyThreshold && _prevJoyY <= _kJoyThreshold) {
            // Joystick pushed up → cursor up
            _lastNav = now;
            _selectedIndex = (_selectedIndex - 1).clamp(0, 1);
          } else if (joyY < -_kJoyThreshold && _prevJoyY >= -_kJoyThreshold) {
            // Joystick pushed down → cursor down
            _lastNav = now;
            _selectedIndex = (_selectedIndex + 1).clamp(0, 1);
          }
        }

        // A button (jump) = Confirm, rising edge only
        if (jump && !_prevJump) {
          _prevJoyY = joyY;
          _prevJump = jump;
          _prevCrouch = crouch;
          if (_showSettings) {
            setState(() => _showSettings = false);
          } else if (_selectedIndex == 0) {
            widget.game.startGame(); // widget removed after this
          } else {
            setState(() => _showSettings = true);
          }
          return;
        }

        // B button (crouch) = Back from settings
        if (crouch && !_prevCrouch && _showSettings) {
          _prevJoyY = joyY;
          _prevJump = jump;
          _prevCrouch = crouch;
          setState(() => _showSettings = false);
          return;
        }

        _prevJoyY = joyY;
        _prevJump = jump;
        _prevCrouch = crouch;
      }
    }

    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xCC000833),
      child: _showSettings ? _buildSettings() : _buildMenu(),
    );
  }

  Widget _buildMenu() => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'MARIO  CAT',
              style: TextStyle(
                color: Colors.white,
                fontSize: 52,
                fontWeight: FontWeight.bold,
                letterSpacing: 6,
                decoration: TextDecoration.none,
              ),
            ),
            const SizedBox(height: 48),
            _menuItem(
              index: 0,
              child: ElevatedButton(
                onPressed: widget.game.startGame,
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 64, vertical: 20),
                ),
                child:
                    const Text('開始遊戲', style: TextStyle(fontSize: 26)),
              ),
            ),
            const SizedBox(height: 20),
            _menuItem(
              index: 1,
              child: OutlinedButton(
                onPressed: () => setState(() => _showSettings = true),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white54),
                  padding: const EdgeInsets.symmetric(
                      horizontal: 64, vertical: 20),
                ),
                child:
                    const Text('遊戲設定', style: TextStyle(fontSize: 26)),
              ),
            ),
          ],
        ),
      );

  // Wraps a menu button with a yellow glow border when selected
  Widget _menuItem({required int index, required Widget child}) {
    final sel = _selectedIndex == index;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      padding: const EdgeInsets.all(3),
      decoration: sel
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.yellowAccent, width: 2.5),
              boxShadow: [
                BoxShadow(
                  color: Colors.yellowAccent.withValues(alpha: 0.25),
                  blurRadius: 14,
                  spreadRadius: 2,
                ),
              ],
            )
          : const BoxDecoration(),
      child: child,
    );
  }

  Widget _buildSettings() {
    final ws = widget.game.wsServer;
    final esp32s = ws?.esp32sConnected ?? false;
    final esp32cam = ws?.esp32camConnected ?? false;
    final count = ws?.clientCount ?? 0;

    return Center(
      child: Container(
        width: 480,
        padding: const EdgeInsets.all(32),
        decoration: BoxDecoration(
          color: const Color(0xEE001133),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white24),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '遊戲設定',
              style: TextStyle(
                color: Colors.white,
                fontSize: 28,
                fontWeight: FontWeight.bold,
                decoration: TextDecoration.none,
              ),
            ),
            const Divider(color: Colors.white24, height: 32),
            _infoRow('伺服器 IP', _ip),
            _infoRow('WebSocket Port', '8080'),
            _infoRow('已連線裝置', '$count 台'),
            const SizedBox(height: 8),
            _statusRow('ESP32 控制器', esp32s),
            _statusRow('ESP32-CAM', esp32cam),
            const SizedBox(height: 28),
            TextButton.icon(
              onPressed: () => setState(() => _showSettings = false),
              icon: const Icon(Icons.arrow_back, color: Colors.white70),
              label: const Text(
                '返回  [B]',
                style: TextStyle(
                    color: Colors.white70,
                    fontSize: 20,
                    decoration: TextDecoration.none),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _infoRow(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Text('$label：  ',
              style: const TextStyle(
                  color: Colors.white54,
                  fontSize: 18,
                  decoration: TextDecoration.none)),
          Text(value,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  decoration: TextDecoration.none)),
        ]),
      );

  Widget _statusRow(String label, bool connected) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Text('$label：  ',
              style: const TextStyle(
                  color: Colors.white54,
                  fontSize: 18,
                  decoration: TextDecoration.none)),
          Icon(
            connected ? Icons.check_circle : Icons.cancel,
            color: connected ? Colors.greenAccent : Colors.redAccent,
            size: 22,
          ),
          const SizedBox(width: 8),
          Text(
            connected ? '已連線' : '未連線',
            style: TextStyle(
              color: connected ? Colors.greenAccent : Colors.redAccent,
              fontSize: 18,
              decoration: TextDecoration.none,
            ),
          ),
        ]),
      );
}

// ─── 遊戲結束 / 過關 ──────────────────────────────────────────────────────────

class _EndOverlay extends StatefulWidget {
  final MarioGame game;
  final String label;
  final Color labelColor;
  final String buttonText;

  const _EndOverlay({
    required this.game,
    required this.label,
    required this.labelColor,
    required this.buttonText,
  });

  @override
  State<_EndOverlay> createState() => _EndOverlayState();
}

class _EndOverlayState extends State<_EndOverlay> {
  int _selectedIndex = 0; // 0=重新開始, 1=返回選單
  double _prevJoyY = 0;
  bool _prevJump = false;
  DateTime _lastNav = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) => _tick());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _tick() {
    if (!mounted || kIsWeb) return;
    final ws = widget.game.wsServer;
    if (ws == null || !ws.esp32sConnected) return;

    final input = widget.game.inputState;
    final now = DateTime.now();
    final joyY = input.joystickY;
    final jump = input.jump;

    final canNav =
        now.difference(_lastNav).inMilliseconds > _kNavCooldownMs;
    if (canNav) {
      if (joyY > _kJoyThreshold && _prevJoyY <= _kJoyThreshold) {
        _lastNav = now;
        setState(() => _selectedIndex = (_selectedIndex - 1).clamp(0, 1));
      } else if (joyY < -_kJoyThreshold && _prevJoyY >= -_kJoyThreshold) {
        _lastNav = now;
        setState(() => _selectedIndex = (_selectedIndex + 1).clamp(0, 1));
      }
    }

    // A button (jump) = Confirm, rising edge
    if (jump && !_prevJump) {
      _prevJoyY = joyY;
      _prevJump = jump;
      if (_selectedIndex == 0) {
        widget.game.restartGame();
      } else {
        widget.game.backToMenu();
      }
      return;
    }

    _prevJoyY = joyY;
    _prevJump = jump;
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black54,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.label,
              style: TextStyle(
                color: widget.labelColor,
                fontSize: 48,
                fontWeight: FontWeight.bold,
                decoration: TextDecoration.none,
              ),
            ),
            const SizedBox(height: 32),
            _endItem(
              index: 0,
              child: ElevatedButton(
                onPressed: widget.game.restartGame,
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 48, vertical: 16),
                ),
                child: Text(widget.buttonText,
                    style: const TextStyle(fontSize: 24)),
              ),
            ),
            const SizedBox(height: 16),
            _endItem(
              index: 1,
              child: TextButton(
                onPressed: widget.game.backToMenu,
                child: const Text(
                  '返回選單',
                  style: TextStyle(
                      color: Colors.white70,
                      fontSize: 20,
                      decoration: TextDecoration.none),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _endItem({required int index, required Widget child}) {
    final sel = _selectedIndex == index;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      padding: const EdgeInsets.all(3),
      decoration: sel
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.yellowAccent, width: 2.5),
              boxShadow: [
                BoxShadow(
                  color: Colors.yellowAccent.withValues(alpha: 0.25),
                  blurRadius: 14,
                  spreadRadius: 2,
                ),
              ],
            )
          : const BoxDecoration(),
      child: child,
    );
  }
}
