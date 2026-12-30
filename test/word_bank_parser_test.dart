import 'package:flutter_test/flutter_test.dart';
import 'package:uncover_agent/services/word_bank_parser.dart';

void main() {
  group('WordBankSmartParser', () {
    test('解析“词库名 + 逐行 平民词 - 卧底词”', () {
      final preview = WordBankSmartParser.parse('''
词库名：深夜食堂

火锅 - 串串香
小笼包 - 灌汤包
螺蛳粉 - 酸辣粉
''');
      expect(preview.detectedName, '深夜食堂');
      expect(preview.formatLabel, '逐行词对');
      expect(preview.pairs.length, 3);
      expect(preview.pairs[0].civilian, '火锅');
      expect(preview.pairs[0].undercover, '串串香');
      expect(preview.pairs[2].undercover, '酸辣粉');
      expect(preview.skippedLines, isEmpty);
    });

    test('剥离 Markdown 代码块、标题、编号列表与 AI 客套话', () {
      final preview = WordBankSmartParser.parse('''
以下是 30 组词库，请查收：

```text
# 露营专场

1. 帐篷 - 天幕
2. 睡袋 - 防潮垫
3. 烧烤架 - 卡式炉
```

希望这些词对能帮到你！
''');
      expect(preview.detectedName, '露营专场');
      expect(preview.pairs.length, 3);
      expect(preview.pairs[0].civilian, '帐篷');
      expect(preview.pairs[1].undercover, '防潮垫');
      expect(preview.skippedLines, isEmpty);
    });

    test('解析 Markdown 表格（含反向列顺序与序号列）', () {
      final preview = WordBankSmartParser.parse('''
| 序号 | 卧底词 | 平民词 |
| --- | --- | --- |
| 1 | 麻辣烫 | 火锅 |
| 2 | 灌汤包 | 小笼包 |
''');
      expect(preview.formatLabel, '表格');
      expect(preview.pairs.length, 2);
      expect(preview.pairs[0].civilian, '火锅');
      expect(preview.pairs[0].undercover, '麻辣烫');
      expect(preview.pairs[1].civilian, '小笼包');
      expect(preview.pairs[1].undercover, '灌汤包');
    });

    test('解析“平民/卧底”标签（同行与跨行）', () {
      final preview = WordBankSmartParser.parse('''
平民词：火锅 卧底词：麻辣烫
平民：小笼包
卧底：灌汤包
平民词：螺蛳粉，卧底词：酸辣粉
''');
      expect(preview.pairs.length, 3);
      expect(preview.pairs[1].civilian, '小笼包');
      expect(preview.pairs[1].undercover, '灌汤包');
      expect(preview.pairs[2].civilian, '螺蛳粉');
    });

    test('解析多种分隔符与带角色标注的写法', () {
      final preview = WordBankSmartParser.parse('''
火锅 vs 麻辣烫
小笼包 / 灌汤包
烧麦：春卷
1、锅贴（平民） - 生煎（卧底）
''');
      expect(preview.pairs.length, 4);
      expect(preview.pairs[0].civilian, '火锅');
      expect(preview.pairs[1].undercover, '灌汤包');
      expect(preview.pairs[2].civilian, '烧麦');
      expect(preview.pairs[3].civilian, '锅贴');
      expect(preview.pairs[3].undercover, '生煎');
    });

    test('解析 JSON（对象格式带 name 与 pairs）', () {
      final preview = WordBankSmartParser.parse('''
{
  "name": "怀旧零食",
  "pairs": [
    {"civilian": "辣条", "undercover": "肉松饼"},
    {"civilian": "跳跳糖", "undercover": "麦丽素"}
  ]
}
''');
      expect(preview.formatLabel, 'JSON');
      expect(preview.detectedName, '怀旧零食');
      expect(preview.pairs.length, 2);
      expect(preview.pairs[1].civilian, '跳跳糖');
    });

    test('解析带 UTF-8 BOM 的 TOML', () {
      final preview = WordBankSmartParser.parse('\uFEFFname = "美食"\n\n[[pairs]]\ncivilian = "火锅"\nundercover = "串串香"\n');
      expect(preview.formatLabel, 'TOML');
      expect(preview.detectedName, '美食');
      expect(preview.pairs.single.civilian, '火锅');
      expect(preview.pairs.single.undercover, '串串香');
    });

    test('自动去重并跳过同词、空词与过长词', () {
      final preview = WordBankSmartParser.parse('''
火锅 - 串串香
串串香 - 火锅
火锅 - 火锅
苹果 - 梨
苹果 - 超级无敌好吃到爆炸的苹果派
''');
      expect(preview.pairs.length, 2);
      expect(preview.duplicateCount, 1);
      expect(preview.skippedLines.length, 2);
      expect(preview.skippedLines.any((line) => line.contains('相同')), isTrue);
      expect(preview.skippedLines.any((line) => line.contains('无法拆成两个词')), isTrue);
    });

    test('没有任何有效词对时抛出 FormatException', () {
      expect(
        () => WordBankSmartParser.parse('今天天气不错，适合出门走走。'),
        throwsA(isA<FormatException>()),
      );
      expect(() => WordBankSmartParser.parse('   '), throwsA(isA<FormatException>()));
    });

    test('AI 提示词模板包含主题、数量与格式要求', () {
      final prompt = WordBankSmartParser.buildAiPromptTemplate(topic: '露营', count: 20);
      expect(prompt, contains('露营'));
      expect(prompt, contains('20 组词对'));
      expect(prompt, contains('词库名：露营'));
      expect(prompt, contains('平民词 - 卧底词'));

      final fallback = WordBankSmartParser.buildAiPromptTemplate();
      expect(fallback, contains('美食'));
      expect(fallback, contains('30 组词对'));
    });
  });
}
