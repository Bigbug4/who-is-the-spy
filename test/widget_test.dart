import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uncover_agent/models/game_models.dart';
import 'package:uncover_agent/screens/host_screen.dart';
import 'package:uncover_agent/screens/result_screen.dart';
import 'package:uncover_agent/screens/setup_screen.dart';
import 'package:uncover_agent/screens/smart_import_screen.dart';
import 'package:uncover_agent/services/sound_service.dart';
import 'package:uncover_agent/services/word_pool_service.dart';
import 'package:uncover_agent/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const launchChannel = MethodChannel('plugins.flutter.io/url_launcher');

  setUpAll(() {
    SoundService.enabled = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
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
}
