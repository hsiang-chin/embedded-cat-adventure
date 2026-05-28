import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';

enum GameSound {
  jump,
  catHit,
  ratHit,
  ratDead,
  potionCollect,
  gameOver,
  stageClear,
}

/// Programmatic retro sound effects — generates 16-bit PCM WAV in memory.
class GameSounds {
  static const int _sr = 22050;
  static final Map<GameSound, Uint8List> _cache = {};
  static bool _initialized = false;

  static void init() {
    if (_initialized) return;
    _initialized = true;
    _cache[GameSound.jump] = _sweep(200, 520, 0.12, 0.4);
    _cache[GameSound.catHit] = _square(130, 0.22, 0.55);
    _cache[GameSound.ratHit] = _sweep(650, 280, 0.09, 0.38);
    _cache[GameSound.ratDead] =
        _seq([[490.0, 0.07], [330.0, 0.07], [185.0, 0.12]], 0.40);
    _cache[GameSound.potionCollect] =
        _seq([[523.0, 0.08], [659.0, 0.08], [784.0, 0.14]], 0.46);
    _cache[GameSound.gameOver] =
        _seq([[440.0, 0.15], [330.0, 0.15], [220.0, 0.30]], 0.32);
    _cache[GameSound.stageClear] =
        _seq([[523.0, 0.08], [659.0, 0.08], [784.0, 0.08], [1047.0, 0.24]], 0.46);
  }

  /// Play a sound. Fire-and-forget; each call creates an ephemeral player
  /// that self-disposes when playback completes.
  static void play(GameSound sound) {
    final bytes = _cache[sound];
    if (bytes == null) return;
    final player = AudioPlayer();
    player.play(BytesSource(bytes)).ignore();
    player.onPlayerComplete.listen((_) => player.dispose());
  }

  // ── Generators ────────────────────────────────────────────────────────────

  /// Sine-wave frequency sweep from [f0] to [f1] over [dur] seconds.
  static Uint8List _sweep(double f0, double f1, double dur, double amp) {
    final n = (dur * _sr).round();
    final pcm = Int16List(n);
    double phase = 0;
    for (int i = 0; i < n; i++) {
      final progress = i / n;
      final f = f0 + (f1 - f0) * progress;
      final env = progress > 0.75 ? (1.0 - progress) / 0.25 : 1.0;
      pcm[i] = _s(math.sin(phase) * amp * env);
      phase = (phase + 2 * math.pi * f / _sr) % (2 * math.pi);
    }
    return _wav(pcm);
  }

  /// Square-wave buzz (good for hit/damage feel).
  static Uint8List _square(double freq, double dur, double amp) {
    final n = (dur * _sr).round();
    final pcm = Int16List(n);
    final period = _sr / freq;
    for (int i = 0; i < n; i++) {
      final env = 1.0 - i / n; // linear fade out
      final s = (i % period.round()) < (period / 2) ? 1.0 : -1.0;
      pcm[i] = _s(s * amp * env);
    }
    return _wav(pcm);
  }

  /// Sequence of sine tones: [[freq, dur], ...]. Phase is continuous across notes.
  static Uint8List _seq(List<List<double>> notes, double amp) {
    final totalN =
        notes.fold<int>(0, (acc, n) => acc + (n[1] * _sr).round());
    final pcm = Int16List(totalN);
    int offset = 0;
    double phase = 0;
    for (final note in notes) {
      final freq = note[0];
      final n = (note[1] * _sr).round();
      for (int i = 0; i < n; i++) {
        final env = i < n * 0.85 ? 1.0 : (n - i) / (n * 0.15);
        pcm[offset + i] = _s(math.sin(phase) * amp * env);
        phase = (phase + 2 * math.pi * freq / _sr) % (2 * math.pi);
      }
      offset += n;
    }
    return _wav(pcm);
  }

  // ── WAV helpers ───────────────────────────────────────────────────────────

  static int _s(double v) => (v * 32767).round().clamp(-32768, 32767);

  static Uint8List _wav(Int16List pcm) {
    final dataBytes = pcm.length * 2;
    final buf = ByteData(44 + dataBytes);
    int o = 0;
    void str(String v) {
      for (final c in v.codeUnits) {
        buf.setUint8(o++, c);
      }
    }
    void u16(int v) { buf.setUint16(o, v, Endian.little); o += 2; }
    void u32(int v) { buf.setUint32(o, v, Endian.little); o += 4; }

    str('RIFF'); u32(36 + dataBytes);
    str('WAVE');
    str('fmt '); u32(16); u16(1 /*PCM*/); u16(1 /*mono*/);
    u32(_sr); u32(_sr * 2 /*byteRate*/); u16(2 /*blockAlign*/); u16(16);
    str('data'); u32(dataBytes);
    for (final sample in pcm) {
      buf.setInt16(o, sample, Endian.little);
      o += 2;
    }
    return buf.buffer.asUint8List();
  }
}
