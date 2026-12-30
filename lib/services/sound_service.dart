import 'dart:convert';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sound_catalog.dart';

export 'sound_catalog.dart';

/// 音效播放与配置中心。
///
/// 特性：
///   - 多套风格音效包（[SoundPacks]），可在运行期切换并持久化；
///   - 每个场景（[SoundCue]）可用本地音频文件单独替换（自定义覆盖），持久化在应用私有目录；
///   - 一键静音/恢复（[setEnabled] / [toggleEnabled]），立即停止正在播放的音效；
///   - 所有播放调用都静默降级：插件不可用、设备静音或测试环境都不会影响游戏流程。
class SoundService {
  SoundService._();

  static const String prefEnabledKey = 'sound_enabled';
  static const String prefPackKey = 'sound_pack_id';
  static const String prefCustomKey = 'sound_custom_overrides';

  /// 自定义音效文件大小上限（3 MB，约等于 30 秒 mp3 / 3 秒无损，远超 2–3 秒的短音效需求）。
  static const int maxCustomFileBytes = 3 * 1024 * 1024;

  /// 允许自定义替换的音频扩展名。
  static const List<String> allowedCustomExtensions = ['mp3', 'wav', 'ogg', 'm4a', 'aac', 'flac'];

  /// 测试 / 无声环境钩子：为 true 时不触碰原生播放器（仍会记录开关状态与 [lastCue]）。
  static bool muteAudio = false;

  /// 最近一次请求播放的场景（便于测试与排查；静音时也会记录）。
  static SoundCue? lastCue;

  static bool _enabled = true;

  /// 音效总开关（运行时读值）。
  static bool get enabled => _enabled;

  /// 直接改开关而不落盘（仅测试用；业务代码请用 [setEnabled] / [toggleEnabled]）。
  static set enabled(bool value) {
    _enabled = value;
    enabledNotifier.value = value;
  }

  /// 总开关变更通知（供界面一键静音按钮监听）。
  static final ValueNotifier<bool> enabledNotifier = ValueNotifier<bool>(true);

  static String _packId = SoundPacks.defaultPackId;

  /// 当前音效包 id。
  static String get packId => _packId;

  /// 当前音效包变更通知。
  static final ValueNotifier<String> packNotifier = ValueNotifier<String>(SoundPacks.defaultPackId);

  /// 当前生效的音效包。
  static SoundPack get activePack => SoundPacks.byId(_packId);

  static final Map<SoundCue, String> _customFiles = <SoundCue, String>{};

  /// 自定义覆盖：场景 → 应用私有目录内的文件名。变更时通知界面刷新。
  static final ValueNotifier<Map<SoundCue, String>> customNotifier =
      ValueNotifier<Map<SoundCue, String>>(const <SoundCue, String>{});

  static AudioPlayer? _player;
  static DateTime _lastPlayedAt = DateTime.fromMillisecondsSinceEpoch(0);

  // ---------------------------------------------------------------------------
  // 初始化与持久化
  // ---------------------------------------------------------------------------

  /// 应用启动时调用：读取偏好（开关 / 音效包 / 自定义覆盖）并准备播放器。
  /// 可重复调用（测试中每个用例前重置状态）。
  static Future<void> init() async {
    await _loadPrefs();
    if (muteAudio) return;
    try {
      final player = _player ??= AudioPlayer();
      await player.setReleaseMode(ReleaseMode.stop);
    } catch (_) {
      // 音效属于增强体验，初始化失败不阻塞启动。
    }
  }

  static Future<void> _loadPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _enabled = prefs.getBool(prefEnabledKey) ?? true;
      final savedPack = prefs.getString(prefPackKey);
      _packId = SoundPacks.all.any((pack) => pack.id == savedPack)
          ? savedPack!
          : SoundPacks.defaultPackId;

      _customFiles.clear();
      final raw = prefs.getString(prefCustomKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          decoded.forEach((key, value) {
            final cue = SoundCue.byId(key.toString());
            if (cue != null && value is String && value.isNotEmpty) {
              _customFiles[cue] = value;
            }
          });
        }
      }
    } catch (_) {
      // 偏好损坏时回退默认值。
    }
    enabledNotifier.value = _enabled;
    packNotifier.value = _packId;
    customNotifier.value = Map<SoundCue, String>.unmodifiable(_customFiles);
  }

  static Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(prefEnabledKey, _enabled);
      await prefs.setString(prefPackKey, _packId);
      await prefs.setString(
        prefCustomKey,
        jsonEncode(<String, String>{
          for (final entry in _customFiles.entries) entry.key.id: entry.value,
        }),
      );
    } catch (_) {
      // 持久化失败不影响本次会话内的设置。
    }
  }

  // ---------------------------------------------------------------------------
  // 播放
  // ---------------------------------------------------------------------------

  /// 播放某场景音效（优先使用该场景的自定义替换音源，否则用当前音效包资源）。
  ///
  /// [force] 为 true 时忽略总开关（用于设置页的主动试听）。
  static void play(SoundCue cue, {bool haptic = false, bool force = false}) {
    if (haptic) {
      HapticFeedback.selectionClick();
    }
    lastCue = cue;
    if (!force && !_enabled) return;
    if (_debounced()) return;
    _playInternal(cue, packId: null, bypassEnabled: force);
  }

  /// 试听某个指定音效包里的场景（不受当前音效包与总开关影响）。
  static void previewPackCue(String packId, SoundCue cue) {
    lastCue = cue;
    if (_debounced()) return;
    _playInternal(cue, packId: packId, bypassEnabled: true);
  }

  /// 试听当前配置下的某场景（含自定义替换与当前音效包）。
  static void previewCue(SoundCue cue) {
    lastCue = cue;
    if (_debounced()) return;
    _playInternal(cue, packId: null, bypassEnabled: true);
  }

  static bool _debounced() {
    final now = DateTime.now();
    if (now.difference(_lastPlayedAt).inMilliseconds < 30) return true;
    _lastPlayedAt = now;
    return false;
  }

  static Future<void> _playInternal(SoundCue cue, {String? packId, bool bypassEnabled = false}) async {
    if (muteAudio) return;
    if (!bypassEnabled && !_enabled) return;
    try {
      final clip = SoundPacks.byId(packId ?? _packId).clipFor(cue);
      // 自定义替换只作用于“当前实际使用”的音源（指定试听某内置包时不混入）
      if (packId == null) {
        final custom = await _customFileFor(cue);
        if (custom != null) {
          final ok = await _tryPlay(DeviceFileSource(custom.path), clip.effectiveVolume(cue));
          if (ok) return;
        }
      }
      await _tryPlay(AssetSource(clip.asset), clip.effectiveVolume(cue));
    } catch (_) {
      // 静默降级：任何播放异常都不影响游戏流程。
    }
  }

  static Future<bool> _tryPlay(Source source, double volume) async {
    AudioPlayer player;
    try {
      player = _player ??= AudioPlayer();
    } catch (_) {
      return false;
    }
    try {
      await player.stop();
      await player.play(source, volume: volume, mode: PlayerMode.lowLatency);
      return true;
    } catch (_) {
      // 某些自定义格式（如 m4a）低延迟模式不支持，回退到媒体播放器。
      try {
        await player.play(source, volume: volume, mode: PlayerMode.mediaPlayer);
        return true;
      } catch (_) {
        return false;
      }
    }
  }

  /// 立即停止当前播放（例如一键静音时）。
  static Future<void> stop() async {
    if (muteAudio) return;
    try {
      await _player?.stop();
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // 总开关 / 音效包
  // ---------------------------------------------------------------------------

  /// 设置总开关：关闭时立即停止当前音效；开启时播放一声确认音。返回新状态。
  static Future<bool> setEnabled(bool value) async {
    if (_enabled == value) return _enabled;
    _enabled = value;
    enabledNotifier.value = value;
    HapticFeedback.selectionClick();
    if (!value) {
      await stop();
    } else {
      play(SoundCue.confirm, force: true);
    }
    await _persist();
    return value;
  }

  /// 一键切换总开关，返回新状态。
  static Future<bool> toggleEnabled() => setEnabled(!_enabled);

  /// 切换音效包（持久化）。返回是否发生变更；无效 id 或未变化返回 false。
  static Future<bool> selectPack(String id) async {
    if (!SoundPacks.all.any((pack) => pack.id == id)) return false;
    if (_packId == id) return false;
    _packId = id;
    packNotifier.value = id;
    HapticFeedback.selectionClick();
    await _persist();
    return true;
  }

  // ---------------------------------------------------------------------------
  // 自定义音效（单场景替换）
  // ---------------------------------------------------------------------------

  /// 该场景当前是否被自定义音频替换。
  static bool isCustom(SoundCue cue) => _customFiles.containsKey(cue);

  /// 该场景自定义音频的文件名（应用私有目录内），未替换时为 null。
  static String? customFileName(SoundCue cue) => _customFiles[cue];

  /// 导入并启用一个自定义音效文件（校验扩展名与大小）。
  ///
  /// 抛出 [ArgumentError] 表示校验失败（消息可直接展示给用户）。
  static Future<void> importCustomSound(
    SoundCue cue, {
    required String fileName,
    required List<int> bytes,
  }) async {
    if (bytes.isEmpty) {
      throw ArgumentError('音频文件是空的，请重新选择');
    }
    if (bytes.length > maxCustomFileBytes) {
      throw ArgumentError('音频文件超过 3 MB，建议选择 2–3 秒的短音效');
    }
    final ext = _extensionOf(fileName);
    if (!allowedCustomExtensions.contains(ext)) {
      throw ArgumentError('不支持的格式 .$ext，请选择 mp3 / wav / ogg / m4a / aac / flac');
    }
    final dir = await _customDir();
    final sep = Platform.pathSeparator;
    final safeName = '${cue.id}_${DateTime.now().millisecondsSinceEpoch}.$ext';
    final target = File('${dir.path}$sep$safeName');
    // 文件很小（≤ 3 MB），用同步写盘换取确定性：写完才记入偏好，避免异步竞态。
    target.writeAsBytesSync(bytes, flush: true);

    final previous = _customFiles[cue];
    _customFiles[cue] = safeName;
    customNotifier.value = Map<SoundCue, String>.unmodifiable(_customFiles);
    if (previous != null && previous != safeName) {
      try {
        final oldFile = File('${dir.path}$sep$previous');
        if (oldFile.existsSync()) oldFile.deleteSync();
      } catch (_) {}
    }
    await _persist();
  }

  /// 取消某场景的自定义替换，恢复为当前音效包的内置音效。
  static Future<void> clearCustomSound(SoundCue cue) async {
    final previous = _customFiles.remove(cue);
    if (previous == null) return;
    customNotifier.value = Map<SoundCue, String>.unmodifiable(_customFiles);
    try {
      final dir = await _customDir();
      final file = File('${dir.path}${Platform.pathSeparator}$previous');
      if (file.existsSync()) file.deleteSync();
    } catch (_) {}
    await _persist();
  }

  /// 清空全部自定义替换。
  static Future<void> clearAllCustomSounds() async {
    if (_customFiles.isEmpty) return;
    final previous = _customFiles.values.toList();
    _customFiles.clear();
    customNotifier.value = const <SoundCue, String>{};
    try {
      final dir = await _customDir();
      for (final name in previous) {
        final file = File('${dir.path}${Platform.pathSeparator}$name');
        if (file.existsSync()) file.deleteSync();
      }
    } catch (_) {}
    await _persist();
  }

  static Future<Directory> _customDir() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}custom_sounds');
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  static Future<File?> _customFileFor(SoundCue cue) async {
    final name = _customFiles[cue];
    if (name == null) return null;
    try {
      final dir = await _customDir();
      final file = File('${dir.path}${Platform.pathSeparator}$name');
      return file.existsSync() ? file : null;
    } catch (_) {
      return null;
    }
  }

  static String _extensionOf(String fileName) {
    final dot = fileName.lastIndexOf('.');
    if (dot < 0 || dot == fileName.length - 1) return '';
    return fileName.substring(dot + 1).toLowerCase();
  }

  // ---------------------------------------------------------------------------
  // 触感
  // ---------------------------------------------------------------------------

  static void heavyImpact() {
    if (_enabled) HapticFeedback.mediumImpact();
  }

  static void dispose() {
    try {
      _player?.dispose();
    } catch (_) {}
    _player = null;
  }
}
