// 用 Flutter 测试渲染器离屏导出应用界面截图（1080×1920，DPR 3.0 → 逻辑 360×640）。
//
// 运行（会写入 goldens/ 目录）：
//   flutter test tool/screenshot/capture_screens_test.dart --update-goldens
//
// 产物是应用真实界面（Skia 渲染，随仓库代码变化需重跑），用于：
//   - docs/store/screenshots/   OPPO 商店竖版截图（1080×1920）
//   - docs/copyright/           软著用户操作手册配图
//
// 说明：本文件放在 tool/ 下，默认 `flutter test` 不会执行它，避免 golden 基准跨机器比对失败。

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uncover_agent/models/game_models.dart';
import 'package:uncover_agent/screens/host_screen.dart';
import 'package:uncover_agent/screens/result_screen.dart';
import 'package:uncover_agent/screens/setup_screen.dart';
import 'package:uncover_agent/screens/sound_settings_screen.dart';
import 'package:uncover_agent/screens/vote_screen.dart';
import 'package:uncover_agent/services/game_service.dart';
import 'package:uncover_agent/services/sound_service.dart';
import 'package:uncover_agent/services/word_pool_service.dart';
import 'package:uncover_agent/theme/app_theme.dart';

// 截图测试位于 tool/ 目录，需手动屏蔽「仅测试可用」的 lint
// ignore: invalid_use_of_visible_for_testing_member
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

  setUpAll(() async {
    SoundService.muteAudio = true;
    // 测试环境默认字体 Ahem 没有中文字形：把系统等线字体注册为默认字族 Roboto，
    // 让所有未显式指定 fontFamily 的文本（含主题里的 AppBar/对话框样式）都能正常显示中文。
    Future<void> loadFamily(String family, List<String> paths) async {
      final loader = FontLoader(family);
      for (final path in paths) {
        loader.addFont(Future.value(ByteData.view(Uint8List.fromList(File(path).readAsBytesSync()).buffer)));
      }
      await loader.load();
    }

    // Segoe UI Emoji 作为同族后备字体，保证音效包 emoji（🫠👾🎭）正常显示
    await loadFamily('Roboto', ['C:/Windows/Fonts/Deng.ttf', 'C:/Windows/Fonts/Dengb.ttf']);
    // 音效包 emoji（🫠👾🎭）通过 fontFamilyFallback 指定到 Segoe UI Emoji
    await loadFamily('EmojiFont', ['C:/Windows/Fonts/seguiemj.ttf']);
    // 图标字体：测试环境默认不带 MaterialIcons，需从 Flutter SDK 缓存手动加载，否则图标显示为方框
    final sdkRoot = Platform.environment['FLUTTER_ROOT'];
    final iconFont = sdkRoot != null
        ? '$sdkRoot/bin/cache/artifacts/material_fonts/materialicons-regular.otf'
        : 'D:/Android/flutter-3.41.9/flutter/bin/cache/artifacts/material_fonts/materialicons-regular.otf';
    await loadFamily('MaterialIcons', [iconFont]);
  });

  setUp(() async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tempDir = Directory.systemTemp.createTempSync('uncover_shot_');
    PathProviderPlatform.instance = _FakePathProviderPlatform(tempDir.path);
    await SoundService.init();
    // ignore: invalid_use_of_visible_for_testing_member
    PackageInfo.setMockInitialValues(
      appName: '谁是卧底助手',
      packageName: 'com.mistydissipate.uncoveragent',
      version: '1.2.0',
      buildNumber: '3',
      buildSignature: '',
      installerStore: null,
    );
  });

  tearDown(() {
    try {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  /// 1080×1920 物理像素、DPR 3.0、带状态栏/手势条安全区。
  void useFullHdPhone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 3.0;
    const insets = FakeViewPadding(top: 72, bottom: 48);
    tester.view.padding = insets;
    tester.view.viewPadding = insets;
    addTearDown(tester.view.reset);
  }

  /// 主题里显式写死、不带 fontFamily 的 TextStyle（AppBar 标题、对话框等）
  /// 在测试环境会回退到无中文字形的 Ahem，这里统一补上已注册的字体族。
  ThemeData shotTheme() {
    final base = AppTheme.dark;
    const fallback = <String>['EmojiFont'];
    return base.copyWith(
      textTheme: base.textTheme.apply(fontFamilyFallback: fallback),
      appBarTheme: base.appBarTheme.copyWith(
        titleTextStyle: base.appBarTheme.titleTextStyle?.copyWith(fontFamily: 'Roboto', fontFamilyFallback: fallback),
      ),
      dialogTheme: base.dialogTheme.copyWith(
        titleTextStyle: base.dialogTheme.titleTextStyle?.copyWith(fontFamily: 'Roboto', fontFamilyFallback: fallback),
        contentTextStyle: base.dialogTheme.contentTextStyle?.copyWith(fontFamily: 'Roboto', fontFamilyFallback: fallback),
      ),
    );
  }

  Future<void> pumpApp(WidgetTester tester, Widget home) async {
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: shotTheme(),
        home: home,
      ),
    );
    await tester.pumpAndSettle();
  }

  GameSetup makeSetup({int players = 6}) => GameSetup(
        playerCount: players,
        undercoverCount: 1,
        wordBankId: 'default:assets/wordbanks/日常.toml',
        wordBankName: '日常 · 简单',
        revealRoleOnElimination: true,
        randomizeOrder: false,
        playerNames: const ['阿明', '小红', '大壮', '思思', '老王', '小雨'].sublist(0, players),
      );

  testWidgets('01 设置页（首页）', (tester) async {
    useFullHdPhone(tester);
    await pumpApp(tester, const SetupScreen());
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/01_setup.png'));
  });

  testWidgets('02 看词页（翻开词卡）', (tester) async {
    useFullHdPhone(tester);
    await pumpApp(tester, HostScreen(setup: makeSetup()));
    await tester.tap(find.text('点击查看我的词'));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/02_host_reveal.png'));
  });

  testWidgets('03 投票页（已计票）', (tester) async {
    useFullHdPhone(tester);
    final setup = makeSetup();
    final round = GameRound(
      setup: setup,
      players: [
        Player(id: 0, name: '阿明', role: GameRole.civilian, word: '苹果'),
        Player(id: 1, name: '小红', role: GameRole.undercover, word: '梨'),
        Player(id: 2, name: '大壮', role: GameRole.civilian, word: '苹果'),
        Player(id: 3, name: '思思', role: GameRole.civilian, word: '苹果'),
        Player(id: 4, name: '老王', role: GameRole.civilian, word: '苹果'),
        Player(id: 5, name: '小雨', role: GameRole.civilian, word: '苹果'),
      ],
      wordPair: const WordPair(civilian: '苹果', undercover: '梨', category: '日常', difficulty: 'easy'),
      bankName: '日常 · 简单',
    );
    await pumpApp(tester, VoteScreen(round: round, setup: setup));
    // 给几位玩家计票，形成有票数的现场感
    for (final name in ['小红', '小红', '小红', '阿明', '思思', '大壮']) {
      await tester.tap(find.text(name).first);
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/03_vote.png'));
  });

  testWidgets('04 音效与关于页', (tester) async {
    useFullHdPhone(tester);
    await pumpApp(
      tester,
      const SoundSettingsScreen(
        appVersionOverride: '1.2.0',
        buildNumberOverride: '3',
        packageNameOverride: 'com.mistydissipate.uncoveragent',
      ),
    );
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/04_sound_settings.png'));
  });

  testWidgets('05 结算页（平民胜利）', (tester) async {
    useFullHdPhone(tester);
    final setup = makeSetup();
    await pumpApp(
      tester,
      ResultScreen(
        players: [
          Player(id: 0, name: '阿明', role: GameRole.civilian, word: '苹果'),
          Player(id: 1, name: '小红', role: GameRole.undercover, word: '梨', isAlive: false),
          Player(id: 2, name: '大壮', role: GameRole.civilian, word: '苹果'),
          Player(id: 3, name: '思思', role: GameRole.civilian, word: '苹果'),
          Player(id: 4, name: '老王', role: GameRole.civilian, word: '苹果', isAlive: false),
          Player(id: 5, name: '小雨', role: GameRole.civilian, word: '苹果'),
        ],
        setup: setup,
        wordPair: const WordPair(civilian: '苹果', undercover: '梨', category: '日常', difficulty: 'easy'),
        bankName: '日常 · 简单',
        history: const [
          VoteRoundRecord(
            round: 1,
            votesByPlayerId: {0: 2, 4: 3, 1: 1},
            isTie: false,
            eliminatedPlayerId: 4,
            eliminatedRole: GameRole.civilian,
          ),
          VoteRoundRecord(
            round: 2,
            votesByPlayerId: {1: 4, 2: 1},
            isTie: false,
            eliminatedPlayerId: 1,
            eliminatedRole: GameRole.undercover,
          ),
        ],
        civiliansWin: true,
      ),
    );
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/05_result.png'));
  });
}
