import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uncover_agent/models/game_models.dart';
import 'package:uncover_agent/screens/host_screen.dart';
import 'package:uncover_agent/screens/result_screen.dart';
import 'package:uncover_agent/screens/setup_screen.dart';
import 'package:uncover_agent/screens/smart_import_screen.dart';
import 'package:uncover_agent/screens/vote_screen.dart';
import 'package:uncover_agent/services/game_service.dart';
import 'package:uncover_agent/services/sound_service.dart';
import 'package:uncover_agent/services/word_pool_service.dart';
import 'package:uncover_agent/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const launchChannel = MethodChannel('plugins.flutter.io/url_launcher');

  setUpAll(() {
    // 测试环境不触碰原生音频播放器（仍会记录开关状态与最后播放的场景）
    SoundService.muteAudio = true;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SoundService.init();
    SoundService.lastCue = null;
  });

  Future<void> pumpSetupScreen(WidgetTester tester, {Uri? releasePageUri}) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: SetupScreen(releasePageUriOverride: releasePageUri),
      ),
    );
    await tester.pumpAndSettle();
  }

  void mockLaunchChannel({required bool canLaunch, required bool launchResult, void Function(String? url)? onLaunch}) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      launchChannel,
      (call) async {
        final args = call.arguments;
        if (call.method == 'launch' || call.method == 'launchUrl') {
          if (onLaunch != null) {
            if (args is String) {
              onLaunch(args);
            } else if (args is Map) {
              onLaunch((args['url'] ?? args['urlString'])?.toString());
            }
          }
          return launchResult;
        }
        if (call.method == 'canLaunch' || call.method == 'canLaunchUrl') {
          return canLaunch;
        }
        return null;
      },
    );
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(launchChannel, null);
    });
  }

  group('设置页', () {
    testWidgets('前往发布页会直接打开发布页链接（成功）', (tester) async {
      String? launchedUrl;
      mockLaunchChannel(canLaunch: true, launchResult: true, onLaunch: (url) => launchedUrl = url);

      await pumpSetupScreen(tester, releasePageUri: Uri.parse('https://example.com/releases/latest'));
      await tester.tap(find.byTooltip('前往发布页'));
      await tester.pumpAndSettle();

      expect(launchedUrl, 'https://example.com/releases/latest');
      expect(find.text('无法打开发布页，请稍后重试。'), findsNothing);
    });

    testWidgets('前往发布页跳转失败时显示提示', (tester) async {
      mockLaunchChannel(canLaunch: true, launchResult: false);

      await pumpSetupScreen(tester, releasePageUri: Uri.parse('https://example.com/releases/latest'));
      await tester.tap(find.byTooltip('前往发布页'));
      await tester.pumpAndSettle();

      expect(find.text('无法打开发布页，请稍后重试。'), findsOneWidget);
    });

    testWidgets('玩家人数、白板开关与身份汇总联动', (tester) async {
      await pumpSetupScreen(tester);

      expect(find.text('本局身份：平民 3 人 · 卧底 1 人'), findsOneWidget);

      await tester.tap(find.byTooltip('增加玩家'));
      await tester.pumpAndSettle();
      expect(find.text('本局身份：平民 4 人 · 卧底 1 人'), findsOneWidget);

      // 第 1 个开关是“白板卧底”
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      expect(find.text('本局身份：平民 3 人 · 卧底 1 人 · 白板 1 人'), findsOneWidget);

      // 关闭白板后恢复
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      expect(find.text('本局身份：平民 4 人 · 卧底 1 人'), findsOneWidget);
    });

    testWidgets('玩家数降到 4 人时自动修正卧底/白板名额', (tester) async {
      await pumpSetupScreen(tester);

      // 调到 6 人并开启白板，此时卧底最多 1 人
      await tester.tap(find.byTooltip('增加玩家'));
      await tester.tap(find.byTooltip('增加玩家'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      expect(find.text('本局身份：平民 4 人 · 卧底 1 人 · 白板 1 人'), findsOneWidget);

      // 回到 4 人：白板自动关闭，卧底保持 1
      await tester.tap(find.byTooltip('减少玩家'));
      await tester.tap(find.byTooltip('减少玩家'));
      await tester.pumpAndSettle();
      expect(find.text('本局身份：平民 3 人 · 卧底 1 人'), findsOneWidget);
    });
  });

  group('游戏主流程', () {
    testWidgets('看词 → 平票重投 → 淘汰 → 结算 → 再来一局', (tester) async {
      final setup = GameSetup(
        playerCount: 3,
        undercoverCount: 1,
        wordBankId: 'default:assets/wordbanks/日常.toml',
        wordBankName: '日常 · 简单',
        randomizeOrder: false,
        playerNames: const ['阿明', '小红', '大壮'],
      );

      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.dark, home: HostScreen(setup: setup)),
      );
      await tester.pumpAndSettle();

      // 看词：3 位玩家依次翻牌（默认 3 人局：1 卧底 2 平民）
      for (var i = 0; i < 3; i++) {
        expect(find.text('点击查看我的词'), findsOneWidget);
        await tester.tap(find.text('点击查看我的词'));
        await tester.pumpAndSettle();
        final nextLabel = i == 2 ? '全员就绪，开始投票' : '我记住了，下一位';
        expect(find.text(nextLabel), findsOneWidget);
        await tester.tap(find.text(nextLabel));
        await tester.pumpAndSettle();
      }

      // 进入投票页
      expect(find.text('投票淘汰'), findsOneWidget);
      expect(find.text('第 1 轮投票'), findsOneWidget);
      expect(find.text('阿明'), findsOneWidget);
      expect(find.text('小红'), findsOneWidget);
      expect(find.text('大壮'), findsOneWidget);

      // 第 1 轮：阿明 1 票、小红 1 票 → 平票重投
      await tester.tap(find.text('阿明'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('小红'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('结算本轮投票'));
      await tester.pumpAndSettle();
      expect(find.text('平票！进入重投'), findsOneWidget);
      await tester.tap(find.text('重新投票'));
      await tester.pumpAndSettle();
      expect(find.text('第 2 轮投票'), findsOneWidget);

      // 第 2 轮：阿明 2 票 → 淘汰
      await tester.tap(find.text('阿明'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('阿明'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('结算本轮投票'));
      await tester.pumpAndSettle();
      expect(find.text('阿明 出局'), findsOneWidget);
      await tester.tap(find.text('继续'));
      await tester.pumpAndSettle();

      // 3 人局首次淘汰后必然分出胜负
      expect(find.byType(ResultScreen), findsOneWidget);
      expect(find.textContaining('胜利'), findsOneWidget);
      expect(find.text('再来一局'), findsOneWidget);

      // 再来一局回到看词页
      await tester.tap(find.text('再来一局'));
      await tester.pumpAndSettle();
      expect(find.text('查看词汇'), findsOneWidget);
      expect(find.text('点击查看我的词'), findsOneWidget);
    });
  });

  group('词库智能导入', () {
    testWidgets('粘贴 AI 文本 → 解析预览 → 导入并保存用户词库', (tester) async {
      WordBank? imported;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    imported = await Navigator.push<WordBank>(
                      context,
                      MaterialPageRoute(builder: (_) => const SmartImportScreen()),
                    );
                  },
                  child: const Text('打开导入'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开导入'));
      await tester.pumpAndSettle();
      expect(find.text('智能导入词库'), findsOneWidget);

      // 第 2 个输入框是粘贴区域（第 1 个是主题）
      await tester.enterText(
        find.byType(TextField).at(1),
        '词库名：露营专场\n\n帐篷 - 天幕\n睡袋 - 防潮垫\n烧烤架 - 卡式炉',
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('智能解析'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('智能解析'));
      await tester.pumpAndSettle();

      expect(find.text('解析完成'), findsOneWidget);
      expect(find.text('3 组'), findsOneWidget);
      expect(find.text('帐篷'), findsOneWidget);
      expect(find.text('天幕'), findsOneWidget);

      await tester.ensureVisible(find.textContaining('导入到我的词库'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('导入到我的词库'));
      await tester.pumpAndSettle();

      expect(imported, isNotNull);
      expect(imported!.name, '露营专场');
      expect(imported!.entries.length, 3);
      expect(find.text('打开导入'), findsOneWidget);

      final banks = await WordPoolService.loadBanks();
      expect(
        banks.any((bank) => bank.isUser && bank.name == '露营专场' && bank.entries.length == 3),
        isTrue,
      );
    });

    testWidgets('无法解析时给出错误提示', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: SmartImportScreen()),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).at(1), '今天天气不错，适合出门走走');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('智能解析'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('智能解析'));
      await tester.pumpAndSettle();

      expect(find.textContaining('没有识别到有效词对'), findsOneWidget);
      expect(find.text('解析完成'), findsNothing);
    });
  });

  group('版本信息与音效设置（设置页）', () {
    testWidgets('首页常驻显示版本号（来自 PackageInfo）', (tester) async {
      PackageInfo.setMockInitialValues(
        appName: '谁是卧底助手',
        packageName: 'com.mistydissipate.uncoveragent',
        version: '1.2.0',
        buildNumber: '3',
        buildSignature: '',
      );
      await pumpSetupScreen(tester);

      expect(find.text('谁是卧底助手 · v1.2.0（Build 3）'), findsOneWidget);
    });

    testWidgets('设置页可一键关闭音效，并可进入「音效与关于」页', (tester) async {
      await pumpSetupScreen(tester);

      // 音效卡片在滚动区底部，先滚到可见
      await tester.ensureVisible(find.text('音效设置'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('关闭音效'));
      await tester.pumpAndSettle();
      expect(SoundService.enabled, isFalse);
      expect(find.text('音效已关闭，游戏全程静音'), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(SoundService.prefEnabledKey), isFalse);

      await tester.tap(find.text('音效设置'));
      await tester.pumpAndSettle();
      expect(find.text('音效与关于'), findsOneWidget);
      expect(find.text('经典整活'), findsOneWidget);
      expect(find.text('街机 8-bit'), findsOneWidget);
      expect(find.text('使用中'), findsOneWidget);
      expect(find.byTooltip('开启音效'), findsOneWidget);
    });
  });

  group('名场面音效映射', () {
    GameSetup makeSetup({int players = 3, int undercover = 1, int blank = 0}) => GameSetup(
          playerCount: players,
          undercoverCount: undercover,
          blankCount: blank,
          wordBankId: 'test:round',
          wordBankName: '测试词库',
          revealRoleOnElimination: true,
          randomizeOrder: false,
        );

    GameRound makeRound(GameSetup setup, List<Player> players) => GameRound(
          setup: setup,
          players: players,
          wordPair: const WordPair(civilian: '苹果', undercover: '梨', category: '测试', difficulty: 'easy'),
          bankName: '测试词库',
        );

    Player p(int id, String name, GameRole role) => Player(id: id, name: name, role: role, word: '苹果');

    Future<void> pumpVote(WidgetTester tester, GameRound round) async {
      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.dark, home: VoteScreen(round: round, setup: round.setup)),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('错杀平民播放“错杀平民”音效，结算为卧底胜利', (tester) async {
      final setup = makeSetup(players: 3);
      final round = makeRound(setup, [
        p(0, '阿明', GameRole.civilian),
        p(1, '小红', GameRole.undercover),
        p(2, '大壮', GameRole.civilian),
      ]);
      await pumpVote(tester, round);

      await tester.tap(find.text('阿明'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('结算本轮投票'));
      await tester.pumpAndSettle();

      expect(find.text('阿明 出局'), findsOneWidget);
      expect(find.textContaining('误伤了平民'), findsOneWidget);
      expect(SoundService.lastCue, SoundCue.eliminateCivilian);

      // 弹窗内也能一键静音（跳过正在播放的尴尬音效）；页面 AppBar 与本弹窗各有一个喇叭按钮
      await tester.tap(find.byTooltip('关闭音效').last);
      await tester.pumpAndSettle();
      expect(SoundService.enabled, isFalse);
      await SoundService.setEnabled(true);

      await tester.tap(find.text('继续'));
      await tester.pumpAndSettle();
      expect(find.byType(ResultScreen), findsOneWidget);
      expect(find.text('卧底胜利'), findsOneWidget);
      expect(SoundService.lastCue, SoundCue.winUndercover);
    });

    testWidgets('抓到卧底播放“卧底出局”音效，结算为平民胜利', (tester) async {
      final setup = makeSetup(players: 3);
      final round = makeRound(setup, [
        p(0, '阿明', GameRole.civilian),
        p(1, '小红', GameRole.undercover),
        p(2, '大壮', GameRole.civilian),
      ]);
      await pumpVote(tester, round);

      await tester.tap(find.text('小红'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('结算本轮投票'));
      await tester.pumpAndSettle();

      expect(find.text('小红 出局'), findsOneWidget);
      expect(SoundService.lastCue, SoundCue.eliminateUndercover);

      await tester.tap(find.text('继续'));
      await tester.pumpAndSettle();
      expect(find.byType(ResultScreen), findsOneWidget);
      expect(find.text('平民胜利'), findsOneWidget);
      expect(SoundService.lastCue, SoundCue.winCivilian);
    });

    testWidgets('白板出局播放“白板出局”音效，游戏继续', (tester) async {
      final setup = makeSetup(players: 5, undercover: 1, blank: 1);
      final round = makeRound(setup, [
        p(0, '阿明', GameRole.civilian),
        p(1, '小红', GameRole.undercover),
        p(2, '大壮', GameRole.civilian),
        p(3, '小美', GameRole.civilian),
        Player(id: 4, name: '阿强', role: GameRole.blank, word: ''),
      ]);
      await pumpVote(tester, round);

      await tester.tap(find.text('阿强'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('结算本轮投票'));
      await tester.pumpAndSettle();

      expect(find.text('阿强 出局'), findsOneWidget);
      expect(SoundService.lastCue, SoundCue.eliminateBlank);

      await tester.tap(find.text('继续'));
      await tester.pumpAndSettle();
      expect(find.byType(ResultScreen), findsNothing);
      expect(find.text('第 2 轮投票'), findsOneWidget);
    });

    testWidgets('结算页结局音效可一键静音/跳过', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: ResultScreen(
            players: [
              p(0, '阿明', GameRole.civilian),
              p(1, '小红', GameRole.undercover),
            ],
            setup: makeSetup(players: 2),
            wordPair: const WordPair(civilian: '苹果', undercover: '梨', category: '测试', difficulty: 'easy'),
            bankName: '测试词库',
            history: const [],
            civiliansWin: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(SoundService.lastCue, SoundCue.winCivilian);

      await tester.tap(find.byTooltip('关闭音效'));
      await tester.pumpAndSettle();
      expect(SoundService.enabled, isFalse);
      expect(find.text('音效已关闭，点右上角喇叭可随时恢复'), findsOneWidget);
      expect(find.byTooltip('开启音效'), findsOneWidget);
    });
  });

  group('窄屏适配（360dp 宽）', () {
    testWidgets('结算页底部「返回首页 / 再来一局」不溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      const setup = GameSetup(
        playerCount: 2,
        undercoverCount: 1,
        wordBankId: 'test:narrow',
        wordBankName: '测试词库',
        randomizeOrder: false,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: ResultScreen(
            players: [
              Player(id: 0, name: '阿明', role: GameRole.civilian, word: '苹果'),
              Player(id: 1, name: '小红', role: GameRole.undercover, word: '梨', isAlive: false),
            ],
            setup: setup,
            wordPair: const WordPair(civilian: '苹果', undercover: '梨', category: '测试', difficulty: 'easy'),
            bankName: '测试词库',
            history: const [],
            civiliansWin: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('返回首页'), findsOneWidget);
      expect(find.text('再来一局'), findsOneWidget);
    });
  });
}
