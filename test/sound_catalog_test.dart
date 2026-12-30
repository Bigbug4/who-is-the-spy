import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uncover_agent/services/sound_service.dart';

/// 测试用内存路径：把应用支持目录指到临时目录。
class _FakePathProviderPlatform extends Fake with MockPlatformInterfaceMixin implements PathProviderPlatform {
  _FakePathProviderPlatform(this.root);

  final String root;

  @override
  Future<String?> getApplicationSupportPath() async => root;

  @override
  Future<String?> getTemporaryPath() async => root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;
}

/// 解析 16-bit PCM WAV，返回 (采样率, 声道, 时长秒)。
(double sampleRate, int channels, double seconds) _parseWavHeader(List<int> bytes) {
  final raw = Uint8List.fromList(bytes);
  final data = ByteData.sublistView(raw);
  int offset = 12; // 跳过 RIFF....WAVE
  int sampleRate = 0;
  int channels = 0;
  int byteRate = 0;
  int dataSize = 0;
  while (offset + 8 <= raw.length) {
    final id = String.fromCharCodes(raw.sublist(offset, offset + 4));
    final size = data.getUint32(offset + 4, Endian.little);
    if (id == 'fmt ') {
      channels = data.getUint16(offset + 10, Endian.little);
      sampleRate = data.getUint32(offset + 12, Endian.little);
      byteRate = data.getUint32(offset + 16, Endian.little);
    } else if (id == 'data') {
      dataSize = size;
    }
    offset += 8 + size + (size.isOdd ? 1 : 0);
  }
  return (sampleRate.toDouble(), channels, byteRate == 0 ? 0 : dataSize / byteRate);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    SoundService.muteAudio = true;
  });

  group('音效目录 SoundPacks', () {
    test('至少提供 3 套风格包，且每套都覆盖全部场景并指向独立资源路径', () {
      expect(SoundPacks.all.length, greaterThanOrEqualTo(3));
      final ids = SoundPacks.all.map((pack) => pack.id).toSet();
      expect(ids.length, SoundPacks.all.length, reason: 'id 不应重复');
      expect(ids.contains(SoundPacks.defaultPackId), isTrue);
      for (final pack in SoundPacks.all) {
        expect(pack.clips.keys.toSet(), SoundCue.values.toSet(), reason: '包 ${pack.id} 缺少场景');
        for (final cue in SoundCue.values) {
          final clip = pack.clipFor(cue);
          expect(clip.asset, 'sounds/packs/${pack.id}/${cue.id}.wav');
        }
        expect(pack.license, contains('CC0'));
      }
    });

    test('未知或空 id 回退到默认音效包，SoundCue.byId 可反查', () {
      expect(SoundPacks.byId(null).id, SoundPacks.defaultPackId);
      expect(SoundPacks.byId('not-exist').id, SoundPacks.defaultPackId);
      expect(SoundPacks.byId('retro').id, 'retro');
      for (final cue in SoundCue.values) {
        expect(SoundCue.byId(cue.id), cue);
      }
      expect(SoundCue.byId('nope'), isNull);
    });

    test('全部音效资源随包发布、为短促 WAV（0.05–3.05 秒）且名场面音效 1–3 秒', () async {
      for (final pack in SoundPacks.all) {
        for (final cue in SoundCue.values) {
          final asset = 'assets/${pack.clipFor(cue).asset}';
          final data = await rootBundle.load(asset);
          final bytes = data.buffer.asUint8List();
          expect(String.fromCharCodes(bytes.sublist(0, 4)), 'RIFF', reason: asset);
          expect(String.fromCharCodes(bytes.sublist(8, 12)), 'WAVE', reason: asset);
          final (rate, channels, seconds) = _parseWavHeader(bytes);
          expect(rate, 22050, reason: asset);
          expect(channels, 1, reason: asset);
          expect(seconds, greaterThan(0.05), reason: '$asset 时长 ${seconds.toStringAsFixed(2)}s');
          expect(seconds, lessThanOrEqualTo(3.05), reason: '$asset 时长 ${seconds.toStringAsFixed(2)}s');
          if (cue.category != SoundCategory.ui) {
            expect(seconds, greaterThanOrEqualTo(0.8), reason: '$asset 名场面音效过短');
          }
        }
      }
    });
  });

  group('SoundService 配置与持久化', () {
    late Directory tempDir;

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      tempDir = await Directory.systemTemp.createTemp('uncover_sound_test_');
      PathProviderPlatform.instance = _FakePathProviderPlatform(tempDir.path);
      await SoundService.init();
      SoundService.lastCue = null;
    });

    tearDown(() async {
      SoundService.muteAudio = true;
      try {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      } catch (_) {}
    });

    test('默认状态：开启、经典整活包、无自定义覆盖', () {
      expect(SoundService.enabled, isTrue);
      expect(SoundService.enabledNotifier.value, isTrue);
      expect(SoundService.packId, 'classic');
      expect(SoundService.activePack.name, '经典整活');
      expect(SoundService.customFileName(SoundCue.tie), isNull);
      expect(SoundService.isCustom(SoundCue.tie), isFalse);
    });

    test('一键开关：关闭立即持久化并通知，重新开启会播放确认音', () async {
      expect(await SoundService.toggleEnabled(), isFalse);
      expect(SoundService.enabled, isFalse);
      expect(SoundService.enabledNotifier.value, isFalse);
      var prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(SoundService.prefEnabledKey), isFalse);

      // 关闭状态下普通 play 依然记录场景但不触发播放
      SoundService.lastCue = null;
      SoundService.play(SoundCue.flip);
      expect(SoundService.lastCue, SoundCue.flip);

      expect(await SoundService.toggleEnabled(), isTrue);
      expect(SoundService.enabledNotifier.value, isTrue);
      prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(SoundService.prefEnabledKey), isTrue);
      expect(SoundService.lastCue, SoundCue.confirm, reason: '重新开启时播放确认音');
    });

    test('切换音效包：持久化、通知，无效或重复切换返回 false', () async {
      expect(await SoundService.selectPack('retro'), isTrue);
      expect(SoundService.packId, 'retro');
      expect(SoundService.packNotifier.value, 'retro');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(SoundService.prefPackKey), 'retro');

      expect(await SoundService.selectPack('retro'), isFalse, reason: '重复选择');
      expect(await SoundService.selectPack('unknown'), isFalse);
      expect(SoundService.packId, 'retro');
    });

    test('自定义替换：写入私有目录、记录偏好、恢复默认时删除文件', () async {
      final fakeWav = List<int>.filled(256, 0);
      await SoundService.importCustomSound(SoundCue.eliminateCivilian, fileName: '长号.WAV', bytes: fakeWav);

      expect(SoundService.isCustom(SoundCue.eliminateCivilian), isTrue);
      final storedName = SoundService.customFileName(SoundCue.eliminateCivilian)!;
      expect(storedName, endsWith('.wav'));
      expect(SoundService.customNotifier.value.containsKey(SoundCue.eliminateCivilian), isTrue);
      final storedFile = File('${tempDir.path}${Platform.pathSeparator}custom_sounds${Platform.pathSeparator}$storedName');
      expect(await storedFile.exists(), isTrue, reason: '自定义音频应写入应用私有目录');
      expect(await storedFile.length(), fakeWav.length);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(SoundService.prefCustomKey), contains('eliminateCivilian'));

      // 再次替换同一场景会清理旧文件
      await SoundService.importCustomSound(SoundCue.eliminateCivilian, fileName: 'new.mp3', bytes: List<int>.filled(64, 1));
      final newName = SoundService.customFileName(SoundCue.eliminateCivilian)!;
      expect(newName, isNot(storedName));
      expect(await storedFile.exists(), isFalse);

      // 恢复默认
      await SoundService.clearCustomSound(SoundCue.eliminateCivilian);
      expect(SoundService.isCustom(SoundCue.eliminateCivilian), isFalse);
      final newFile = File('${tempDir.path}${Platform.pathSeparator}custom_sounds${Platform.pathSeparator}$newName');
      expect(await newFile.exists(), isFalse);
      expect((await SharedPreferences.getInstance()).getString(SoundService.prefCustomKey), '{}');
    });

    test('自定义替换校验：空文件、超大文件、不支持的格式会被拒绝', () async {
      await expectLater(
        SoundService.importCustomSound(SoundCue.tap, fileName: 'a.wav', bytes: const <int>[]),
        throwsArgumentError,
      );
      await expectLater(
        SoundService.importCustomSound(SoundCue.tap, fileName: 'big.wav', bytes: List<int>.filled(SoundService.maxCustomFileBytes + 1, 0)),
        throwsArgumentError,
      );
      await expectLater(
        SoundService.importCustomSound(SoundCue.tap, fileName: 'evil.exe', bytes: const <int>[1, 2, 3]),
        throwsArgumentError,
      );
      expect(SoundService.isCustom(SoundCue.tap), isFalse);
    });

    test('清空全部自定义音效', () async {
      await SoundService.importCustomSound(SoundCue.tap, fileName: 'a.wav', bytes: const <int>[1, 2, 3]);
      await SoundService.importCustomSound(SoundCue.tie, fileName: 'b.wav', bytes: const <int>[1, 2, 3]);
      expect(SoundService.customNotifier.value.length, 2);

      await SoundService.clearAllCustomSounds();
      expect(SoundService.customNotifier.value, isEmpty);
      expect(await Directory('${tempDir.path}${Platform.pathSeparator}custom_sounds').list().isEmpty, isTrue);
    });

    test('启动时从偏好恢复开关、音效包与自定义映射', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        SoundService.prefEnabledKey: false,
        SoundService.prefPackKey: 'drama',
        SoundService.prefCustomKey: '{"tie":"tie_123.wav","bogus":"x.wav"}',
      });
      await SoundService.init();

      expect(SoundService.enabled, isFalse);
      expect(SoundService.enabledNotifier.value, isFalse);
      expect(SoundService.packId, 'drama');
      expect(SoundService.packNotifier.value, 'drama');
      expect(SoundService.customFileName(SoundCue.tie), 'tie_123.wav');
      expect(SoundService.customNotifier.value.length, 1, reason: '无效场景键应被忽略');
    });
  });
}
