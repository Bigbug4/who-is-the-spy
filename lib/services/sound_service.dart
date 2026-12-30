import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';

/// 内置音效（资源位于 assets/sounds/*.wav，纯本地合成，不联网）。
enum AppSound {
  tap('sounds/tap.wav', 0.35),
  flip('sounds/flip.wav', 0.5),
  next('sounds/next.wav', 0.4),
  confirm('sounds/confirm.wav', 0.5),
  shuffle('sounds/shuffle.wav', 0.45),
  eliminate('sounds/eliminate.wav', 0.55),
  tie('sounds/tie.wav', 0.5),
  tick('sounds/tick.wav', 0.3),
  win('sounds/win.wav', 0.65),
  lose('sounds/lose.wav', 0.6);

  const AppSound(this.asset, this.volume);

  final String asset;
  final double volume;
}

/// 音效与触感反馈。所有调用都做静默降级：设备静音 / 测试环境 / 插件不可用时不影响游戏流程。
class SoundService {
  SoundService._();

  /// 测试中可置为 false 关闭播放。
  static bool enabled = true;
  static AudioPlayer? _player;
  static DateTime _lastPlayedAt = DateTime.fromMillisecondsSinceEpoch(0);

  static Future<void> init() async {
    if (!enabled) return;
    try {
      final player = _player ??= AudioPlayer();
      await player.setReleaseMode(ReleaseMode.stop);
    } catch (_) {
      // 忽略：音效属于增强体验，失败不阻塞启动。
    }
  }

  static void play(AppSound sound, {bool haptic = false}) {
    if (haptic) {
      HapticFeedback.selectionClick();
    }
    if (!enabled) return;

    // 同一帧内连续触发时做轻量去抖，避免重叠播放造成的杂音。
    final now = DateTime.now();
    if (now.difference(_lastPlayedAt).inMilliseconds < 30) return;
    _lastPlayedAt = now;

    _playInternal(sound);
  }

  static Future<void> _playInternal(AppSound sound) async {
    try {
      final player = _player ??= AudioPlayer();
      await player.stop();
      await player.play(
        AssetSource(sound.asset),
        volume: sound.volume,
        mode: PlayerMode.lowLatency,
      );
    } catch (_) {
      // 测试环境或插件不可用时静默忽略。
    }
  }

  static void heavyImpact() {
    if (enabled) HapticFeedback.mediumImpact();
  }

  static void dispose() {
    try {
      _player?.dispose();
    } catch (_) {}
    _player = null;
  }
}
