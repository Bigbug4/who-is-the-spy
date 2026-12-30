import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uncover_agent/services/word_bank_parser.dart';
import 'package:uncover_agent/services/word_pool_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('默认词库全部可加载、数量达标且无重复词对', () async {
    final banks = await WordPoolService.loadBanks();
    final defaults = banks.where((bank) => bank.isDefault).toList();

    expect(defaults.length, 9);
    for (final bank in defaults) {
      expect(bank.entries.length, greaterThanOrEqualTo(40), reason: '${bank.name} 词对过少');
      expect(bank.name, isNot(contains('（easy）')), reason: '难度已改为中文展示');
      for (final pair in bank.entries) {
        expect(pair.civilian, isNotEmpty);
        expect(pair.undercover, isNotEmpty);
        expect(pair.civilian, isNot(pair.undercover));
      }
    }
    expect(defaults.map((b) => b.name).toList(), contains('美食江湖 · 进阶'));
    expect(defaults.map((b) => b.name).toList(), contains('脑洞大开 · 烧脑'));

    // 每个词库内部不允许重复词对
    for (final bank in defaults) {
      final withinBank = <String>{};
      for (final pair in bank.entries) {
        final key = ([pair.civilian, pair.undercover]..sort()).join('|');
        expect(withinBank.add(key), isTrue, reason: '${bank.name} 内部重复: $key');
      }
    }

    // 新增的 6 个主题词库之间、以及与旧词库之间都不允许重复（“大杂烩”是旧词库合集，已知会包含旧词对）
    final seen = <String>{};
    final duplicates = <String>[];
    for (final bank in defaults) {
      if (bank.name.startsWith('大杂烩')) {
        for (final pair in bank.entries) {
          seen.add(([pair.civilian, pair.undercover]..sort()).join('|'));
        }
        continue;
      }
      for (final pair in bank.entries) {
        final key = ([pair.civilian, pair.undercover]..sort()).join('|');
        if (!seen.add(key)) duplicates.add('${bank.name}: $key');
      }
    }
    expect(duplicates, isEmpty);
  });

  test('旧 TOML 导入支持带 BOM 的文本', () async {
    const raw = '\uFEFFname = "带BOM词库"\n\n[[pairs]]\ncivilian = "火锅"\nundercover = "串串香"\n';
    final bank = await WordPoolService.importUserBank(raw);

    expect(bank.name, '带BOM词库');
    expect(bank.entries.length, 1);
    expect(bank.entries.single.civilian, '火锅');
    expect(bank.entries.single.undercover, '串串香');
  });

  test('importSmartText 保存用户词库并可在 loadBanks 中读取', () async {
    final bank = await WordPoolService.importSmartText('''
# 大学宿舍

洗衣房 - 晾衣间
上铺 - 下铺
食堂 - 小卖部
''');

    expect(bank.name, '大学宿舍');
    expect(bank.isUser, isTrue);
    expect(bank.entries.length, 3);
    expect(bank.entries.every((p) => p.category == '大学宿舍'), isTrue);

    final banks = await WordPoolService.loadBanks();
    final saved = banks.where((b) => b.id == bank.id).single;
    expect(saved.name, '大学宿舍');
    expect(saved.entries.length, 3);
    expect(saved.enabled, isTrue);
  });

  test('buildUserBankFromPreview 使用名称覆盖与兜底命名', () async {
    final preview = WordBankSmartParser.parse('火锅 - 串串香\n小笼包 - 灌汤包');
    expect(preview.detectedName, isNull);

    final overridden = WordPoolService.buildUserBankFromPreview(preview, nameOverride: '自定义名');
    expect(overridden.name, '自定义名');

    final fallback = WordPoolService.buildUserBankFromPreview(preview);
    expect(fallback.name, startsWith('我的词库 '));
    expect(fallback.entries.length, 2);
    expect(fallback.entries.first.difficulty, 'custom');
  });

  test('用户词库的启用/停用与删除约束', () async {
    final userBank = await WordPoolService.importSmartText('词库名：测试\n\n甲 - 乙');
    await WordPoolService.setBankEnabled(userBank.id, false);

    var banks = await WordPoolService.loadBanks();
    expect(banks.firstWhere((b) => b.id == userBank.id).enabled, isFalse);

    await WordPoolService.deleteUserBank(userBank.id);
    banks = await WordPoolService.loadBanks();
    expect(banks.any((b) => b.id == userBank.id), isFalse);
  });
}
