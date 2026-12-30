import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uncover_agent/screens/sound_settings_screen.dart';
import 'package:uncover_agent/services/sound_service.dart';
import 'package:uncover_agent/theme/app_theme.dart';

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() {
    SoundService.muteAudio = true;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tempDir = await Directory.systemTemp.createTemp('uncover_sound_ui_');
    PathProviderPlatform.instance = _FakePathProviderPlatform(tempDir.path);
    await SoundService.init();
    SoundService.lastCue = null;
  });

  tearDown(() async {
    try {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<void> pumpScreen(WidgetTester tester, {SoundFilePicker? picker}) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: SoundSettingsScreen(
          pickSoundFile: picker,
          appVersionOverride: '1.2.0',
          buildNumberOverride: '3',
          packageNameOverride: 'com.mistydissipate.uncoveragent',
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('三套风格包可试听并切换，选择结果持久化', (tester) async {
    await pumpScreen(tester);

    expect(find.text('经典整活'), findsOneWidget);
    expect(find.text('街机 8-bit'), findsOneWidget);
    expect(find.text('使用中'), findsOneWidget, reason: '默认只有经典整活在用');

    // 第一处「试听」是经典整活包的试听按钮
    await tester.tap(find.text('试听').first);
    await tester.pumpAndSettle();
    expect(SoundService.lastCue, SoundPacks.classic.previewCue);

    final useRetro = find.text('使用这套').first;
    await tester.ensureVisible(useRetro);
    await tester.pumpAndSettle();
    await tester.tap(useRetro);
    await tester.pumpAndSettle();

    expect(SoundService.packId, 'retro');
    expect(find.text('已切换到「街机 8-bit」'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(SoundService.prefPackKey), 'retro');
    // 切换后会自动试听新包的招牌音效
    expect(SoundService.lastCue, SoundPacks.retro.previewCue);

    // 第三套包在首屏之下（ListView 懒加载），滚动后出现
    await tester.scrollUntilVisible(
      find.text('戏精大片'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('戏精大片'), findsOneWidget);
  });

  testWidgets('关于卡片展示版本、包名与素材声明', (tester) async {
    await pumpScreen(tester);

    final list = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('包名'), 300, scrollable: list);
    await tester.pumpAndSettle();
    expect(find.text('com.mistydissipate.uncoveragent'), findsOneWidget);
    expect(find.text('引擎'), findsOneWidget);

    // 包名/版本等基础信息在「关于」卡片底部，滚动到底可看到素材声明
    await tester.scrollUntilVisible(find.textContaining('等效 CC0'), 300, scrollable: list);
    expect(find.textContaining('等效 CC0'), findsOneWidget);
  });

  test('音频选择类型过滤：同时提供扩展名、MIME 与 iOS 必需的 UTI', () {
    expect(audioFileTypeGroup.extensions, containsAll(<String>['mp3', 'wav', 'ogg', 'm4a', 'aac', 'flac']));
    expect(audioFileTypeGroup.mimeTypes, contains('audio/*'));
    // file_selector_ios 强制要求 uniformTypeIdentifiers 非空，否则 iPhone 上选文件直接抛 ArgumentError
    expect(audioFileTypeGroup.uniformTypeIdentifiers, isNotNull);
    expect(audioFileTypeGroup.uniformTypeIdentifiers, contains('public.audio'));
    expect(audioFileTypeGroup.allowsAny, isFalse);
  });

  testWidgets('替换为本地音频：显示自定义来源、落盘并可恢复默认', (tester) async {
    var pickerCalls = 0;
    final fakeBytes = List<int>.generate(256, (i) => i % 256);
    await pumpScreen(tester, picker: () async {
      pickerCalls += 1;
      return PickedSoundFile(name: '我的长号.wav', bytes: fakeBytes);
    });

    final replaceBtn = find.byTooltip('替换：错杀平民');
    await tester.scrollUntilVisible(replaceBtn, 300, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(replaceBtn);
    await tester.pumpAndSettle();

    expect(pickerCalls, 1);
    expect(SoundService.isCustom(SoundCue.eliminateCivilian), isTrue);
    expect(find.text('自定义'), findsOneWidget);
    expect(find.textContaining('来源：本地文件'), findsOneWidget);
    expect(find.textContaining('已把「错杀平民」替换为 我的长号.wav'), findsOneWidget);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(SoundService.prefCustomKey), contains('eliminateCivilian'));
    final storedName = SoundService.customFileName(SoundCue.eliminateCivilian)!;
    final stored = File('${tempDir.path}${Platform.pathSeparator}custom_sounds${Platform.pathSeparator}$storedName');
    expect(stored.existsSync(), isTrue);

    final restoreBtn = find.byTooltip('恢复默认：错杀平民');
    expect(restoreBtn, findsOneWidget);
    await tester.tap(restoreBtn);
    await tester.pumpAndSettle();

    expect(SoundService.isCustom(SoundCue.eliminateCivilian), isFalse);
    expect(find.text('自定义'), findsNothing);
    expect(find.textContaining('已恢复为内置音效'), findsOneWidget);
    expect(stored.existsSync(), isFalse);
  });

  testWidgets('替换失败（文件过大）时提示原因且不改动配置', (tester) async {
    await pumpScreen(
      tester,
      picker: () async => PickedSoundFile(
        name: 'huge.wav',
        bytes: List<int>.filled(SoundService.maxCustomFileBytes + 1, 0),
      ),
    );

    final replaceBtn = find.byTooltip('替换：平票重投');
    await tester.scrollUntilVisible(replaceBtn, 300);
    await tester.pumpAndSettle();
    await tester.tap(replaceBtn);
    await tester.pumpAndSettle();

    expect(SoundService.isCustom(SoundCue.tie), isFalse);
    expect(find.textContaining('超过 3 MB'), findsOneWidget);
  });

  testWidgets('取消选择文件时不改动配置', (tester) async {
    await pumpScreen(tester, picker: () async => null);

    final replaceBtn = find.byTooltip('替换：平民胜利');
    await tester.scrollUntilVisible(replaceBtn, 300);
    await tester.pumpAndSettle();
    await tester.tap(replaceBtn);
    await tester.pumpAndSettle();

    expect(SoundService.customNotifier.value, isEmpty);
    expect(find.textContaining('已把「'), findsNothing);
  });

  testWidgets('总开关关闭后通过 AppBar 喇叭一键恢复', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.byTooltip('音效总开关'));
    await tester.pumpAndSettle();
    expect(SoundService.enabled, isFalse);
    expect(find.text('音效已关闭，游戏全程静音'), findsOneWidget);

    await tester.tap(find.byTooltip('开启音效'));
    await tester.pumpAndSettle();
    expect(SoundService.enabled, isTrue);
    expect(find.text('音效已开启'), findsOneWidget);
    expect(SoundService.lastCue, SoundCue.confirm);
  });
}
