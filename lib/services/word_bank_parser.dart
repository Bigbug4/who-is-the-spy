import 'dart:convert';

/// 解析出来的词对（不依赖词库存储层，便于单独测试）。
class ParsedWordPair {
  final String civilian;
  final String undercover;

  const ParsedWordPair(this.civilian, this.undercover);
}

/// 智能解析结果：可以直接用于预览确认后再写入用户词库。
class ParsedBankPreview {
  /// 从文本中识别出的词库名（可能为空，由调用方兜底命名）。
  final String? detectedName;

  /// 有效词对（已去重）。
  final List<ParsedWordPair> pairs;

  /// 被忽略的可疑行及原因（用于提示用户）。
  final List<String> skippedLines;

  /// 去重掉的重复词对数量。
  final int duplicateCount;

  /// 识别到的格式描述，如 "JSON"、"TOML"、"Markdown 表格"、"逐行词对"。
  final String formatLabel;

  const ParsedBankPreview({
    required this.detectedName,
    required this.pairs,
    required this.skippedLines,
    required this.duplicateCount,
    required this.formatLabel,
  });

  int get total => pairs.length;
}

/// 词库智能解析器：把 AI 生成 / 手动粘贴的任意常见文本格式解析成词对列表。
///
/// 支持的格式（按优先级自动识别）：
/// 1. JSON：`{"name": "美食", "pairs": [{"civilian": "火锅", "undercover": "麻辣烫"}]}`
/// 2. TOML：`name = "美食"` + `[[pairs]] civilian/undercover = "..."`
/// 3. Markdown 表格 / 竖线分隔：`| 平民词 | 卧底词 |`
/// 4. 标签行：`平民：火锅  卧底：麻辣烫`（可跨两行）
/// 5. 分隔符词对：`火锅 - 麻辣烫`、`火锅 / 麻辣烫`、`火锅 vs 麻辣烫`、`火锅：麻辣烫` 等
/// 6. 空格分隔词对：`火锅 麻辣烫`
/// 7. 词库名：`# 美食专场`、`词库名：美食专场`、`【美食专场】` 或 TOML/JSON 的 name 字段
class WordBankSmartParser {
  WordBankSmartParser._();

  static const String _defaultAiTopic = '美食';

  /// 生成给 AI（豆包、元宝等）的提示词模板。
  static String buildAiPromptTemplate({String topic = '', int count = 30}) {
    final normalizedTopic = topic.trim().isEmpty ? _defaultAiTopic : topic.trim();
    final normalizedCount = count <= 0 ? 30 : count;
    return '你是「谁是卧底」游戏的词库设计助手。请围绕「$normalizedTopic」主题生成 $normalizedCount 组词对，'
        '严格按照下面的格式输出，不要输出编号、解释、Markdown 表格或代码块：\n'
        '\n'
        '词库名：$normalizedTopic\n'
        '\n'
        '每行一组词对，格式为：平民词 - 卧底词\n'
        '\n'
        '必须遵守：\n'
        '1. 每组两个词属于同一类别，意思相近但又有明显区别，玩家能描述却不容易直接说破；\n'
        '2. 每个词 2～6 个汉字，不含标点、空格和英文；\n'
        '3. 两组词不要出现“一个词是另一个词加字”的情况（如“苹果”和“红苹果”），尽量避免两词含有完全相同的字（同类词的常见后缀如“包”“面”“球”可以保留）；\n'
        '4. 两组之间不能重复使用同一个词对，也不要所有词对都按“常见词-冷门词”的顺序排列；\n'
        '5. 词语要通俗，确保大多数玩家都认识，避免生僻词和过于抽象的短语；\n'
        '6. 第一行是词库名，其余每行只写一组“平民词 - 卧底词”。';
  }

  /// 粗略判断文本是否为 TOML 词库格式（供旧导入入口分流用）。
  static bool looksLikeToml(String rawText) {
    return _looksLikeToml(rawText.replaceAll('\uFEFF', '').replaceAll('\r\n', '\n'));
  }

  /// 解析入口：解析失败（没有任何有效词对）抛出 [FormatException]。
  static ParsedBankPreview parse(String rawText, {String? fallbackName}) {
    // 统一处理 BOM、换行、Markdown 代码块围栏
    var text = rawText
        .replaceAll('\uFEFF', '')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');
    text = text.replaceAll(RegExp(r'^\s*```[a-zA-Z0-9_-]*\s*$', multiLine: true), '');
    text = text.trim();

    if (text.isEmpty) {
      throw const FormatException('内容为空，请先粘贴词库文本');
    }

    final trimmed = text;
    // 1) JSON
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      final jsonResult = _tryParseJson(trimmed, fallbackName);
      if (jsonResult != null) return jsonResult;
    }

    // 2) TOML
    if (_looksLikeToml(trimmed)) {
      final tomlResult = _tryParseToml(trimmed, fallbackName);
      if (tomlResult != null) return tomlResult;
    }

    // 3~6) 通用逐行解析
    return _parseLines(trimmed, fallbackName);
  }

  // ---------------------------------------------------------------------------
  // JSON
  // ---------------------------------------------------------------------------

  static ParsedBankPreview? _tryParseJson(String text, String? fallbackName) {
    dynamic decoded;
    try {
      decoded = jsonDecode(text);
    } catch (_) {
      return null;
    }

    String? name;
    final rawEntries = <dynamic>[];

    if (decoded is Map<String, dynamic>) {
      name = _firstNonEmptyString(decoded, const ['name', 'title', '词库名', '词库', '名称']);
      for (final key in const ['pairs', 'entries', 'words', 'list', 'data', 'items']) {
        final value = decoded[key];
        if (value is List) {
          rawEntries.addAll(value);
          break;
        }
      }
    } else if (decoded is List) {
      rawEntries.addAll(decoded);
    } else {
      return null;
    }

    final collector = _PairCollector();
    for (final item in rawEntries) {
      if (item is Map) {
        final civilian = _mapString(item, const ['civilian', '平民', '平民词', 'a', 'word1', 'wordA', 'civilianWord']);
        final undercover = _mapString(item, const ['undercover', '卧底', '卧底词', 'b', 'word2', 'wordB', 'undercoverWord']);
        if (civilian != null || undercover != null) {
          collector.addCandidate(civilian ?? '', undercover ?? '', source: 'JSON 词条');
          continue;
        }
        // 形如 {"平民": "苹果"} 的字符串映射暂不支持成对，按无法识别记录
        collector.skip('JSON 词条无法识别：$item');
      } else if (item is List && item.length >= 2) {
        collector.addCandidate(item[0]?.toString() ?? '', item[1]?.toString() ?? '', source: 'JSON 数组');
      } else if (item is String) {
        final handled = _tryAddInlineLine(item, collector, 0, 'JSON 文本');
        if (!handled) collector.skip('JSON 文本无法拆分：$item');
      } else {
        collector.skip('JSON 词条无法识别：$item');
      }
    }

    if (collector.pairs.isEmpty) return null;
    return collector.build(
      detectedName: _cleanName(name) ?? _cleanName(fallbackName),
      formatLabel: 'JSON',
    );
  }

  static String? _firstNonEmptyString(Map<dynamic, dynamic> map, List<String> keys) {
    for (final key in keys) {
      final value = map[key];
      if (value is String && value.trim().isNotEmpty) return value;
    }
    return null;
  }

  static String? _mapString(Map<dynamic, dynamic> map, List<String> keys) {
    for (final key in keys) {
      final value = map[key];
      if (value != null && value.toString().trim().isNotEmpty) return value.toString();
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // TOML
  // ---------------------------------------------------------------------------

  static bool _looksLikeToml(String text) {
    return RegExp(r'^\s*\[\[\s*(?:pairs|entries)\s*\]\]', multiLine: true).hasMatch(text) ||
        RegExp(r'^\s*(?:civilian|undercover)\s*=', multiLine: true).hasMatch(text);
  }

  static ParsedBankPreview? _tryParseToml(String text, String? fallbackName) {
    final lines = text.split('\n');
    String? name = _cleanName(fallbackName);
    final collector = _PairCollector();
    Map<String, String>? current;
    var sawSection = false;

    void flush() {
      if (current == null) return;
      collector.addCandidate(current!['civilian'] ?? '', current!['undercover'] ?? '', source: 'TOML 词条');
      current = null;
    }

    for (final raw in lines) {
      final line = raw.trim();
      if (line.isEmpty || line.startsWith('#')) continue;

      if (RegExp(r'^\[\[\s*(?:pairs|entries)\s*\]\]$').hasMatch(line)) {
        flush();
        current = <String, String>{};
        sawSection = true;
        continue;
      }

      final kv = RegExp(r'^([A-Za-z_][A-Za-z0-9_-]*)\s*=\s*(?:"(.*)"|' "'(.*)'" r')\s*(?:#.*)?$').firstMatch(line);
      if (kv == null) continue;
      final key = kv.group(1)!;
      final value = _unescape(kv.group(2) ?? kv.group(3) ?? '');
      if (current == null) {
        if ((key == 'name' || key == 'title') && value.trim().isNotEmpty) {
          name = _cleanName(value);
        }
        continue;
      }
      if (key == 'civilian' || key == 'undercover') {
        current![key] = value;
      }
    }
    flush();

    if (collector.pairs.isEmpty) {
      if (sawSection) return null;
      return null;
    }
    return collector.build(detectedName: name, formatLabel: 'TOML');
  }

  static String _unescape(String value) {
    return value.replaceAll('\\"', '"').replaceAll('\\\\', '\\');
  }

  // ---------------------------------------------------------------------------
  // 通用逐行解析
  // ---------------------------------------------------------------------------

  static final RegExp _tableSeparator = RegExp(r'^\|?[\s:|-]+\|?$');
  static final RegExp _lineNamePattern = RegExp(
    r'^(?:词库名|词库名称|词库|名称|标题|主题|name|title)\s*[:：=]\s*(.+)$',
    caseSensitive: false,
  );

  /// 出现在行首时代表“说明文字”，不应被当成词对。
  static final RegExp _noisePrefix = RegExp(
    r'^(?:规则|注意|要求|说明|提示|备注|玩法|格式|示例|输出|主题|背景|原则|任务|目标|提示词|使用方法|小贴士)\s*[:：]',
  );

  /// 明显的说明句关键词（仅在整行未命中其他格式时用于降噪）。
  static const List<String> _noiseKeywords = [
    '提示词',
    '词库设计',
    '生成',
    '请按',
    '每行',
    '每组',
    '不要输出',
    '格式为',
    '必须遵守',
    '以下是',
    '要求如下',
    '规则如下',
    '共',
    '示例：',
    '例如',
  ];

  static const List<String> _separatorChars = ['-', '—', '–', '|', '/', '：', ':', ',', '，', '、', '→', '~', '～', '\\'];

  static ParsedBankPreview _parseLines(String text, String? fallbackName) {
    final lines = text.split('\n');
    final collector = _PairCollector();
    String? detectedName;
    String? pendingCivilian;
    String? pendingCivilianLabel;
    var tableCivCol = 0;
    var tableUndCol = 1;
    var headerDetected = false;
    var usedTable = false;
    var usedLabeled = false;
    var usedSeparator = false;
    var usedSpace = false;

    for (var i = 0; i < lines.length; i++) {
      final rawLine = lines[i];
      var line = rawLine.trim();
      final lineNo = i + 1;

      if (line.isEmpty) {
        pendingCivilian = null;
        pendingCivilianLabel = null;
        continue;
      }

      // 图表分隔线
      if (line.contains('|') && _tableSeparator.hasMatch(line) && line.contains('-')) {
        continue;
      }
      if (RegExp(r'^[-=_*~]{3,}$').hasMatch(line)) continue;

      // Markdown 引用 / 标题
      line = line.replaceFirst(RegExp(r'^>+\s?'), '').trim();
      if (line.startsWith('#')) {
        final heading = _cleanName(line.replaceFirst(RegExp(r'^#+\s*'), ''));
        if (heading != null && heading.isNotEmpty) {
          if (detectedName == null && collector.pairs.isEmpty) detectedName = heading;
        }
        continue;
      }

      // 词库名行
      final nameMatch = _lineNamePattern.firstMatch(_stripEmphasis(line));
      if (nameMatch != null && collector.pairs.isEmpty) {
        final candidate = _cleanName(nameMatch.group(1)!);
        if (candidate != null) {
          detectedName = candidate;
          continue;
        }
      }
      final bracketTitle = RegExp(r'^【(.{1,24})】$').firstMatch(line);
      if (bracketTitle != null && collector.pairs.isEmpty) {
        detectedName = _cleanName(bracketTitle.group(1)!);
        continue;
      }

      // 说明文字降噪
      if (_noisePrefix.hasMatch(line)) {
        pendingCivilian = null;
        continue;
      }
      final rawIsNoisy = _looksLikeInstruction(line) && !_hasExplicitPairShape(line);
      if (rawIsNoisy) {
        pendingCivilian = null;
        continue;
      }
      if (_looksLikeSentence(line) && _matchBothLabels(line) == null) {
        pendingCivilian = null;
        continue;
      }

      // 去掉列表前缀、加粗等修饰
      line = _stripListMarker(_stripEmphasis(line)).trim();
      if (line.isEmpty) continue;

      // 表格 / 竖线分隔
      if (line.contains('|')) {
        final cells = line.split('|').map((cell) => cell.trim()).toList();
        if (cells.isNotEmpty && cells.first.isEmpty) cells.removeAt(0);
        if (cells.isNotEmpty && cells.last.isEmpty) cells.removeLast();
        if (cells.length >= 2) {
          if (_isTableHeader(cells)) {
            final civIndex = cells.indexWhere((cell) => cell.contains('平民') && !cell.contains('卧底'));
            final undIndex = cells.indexWhere((cell) => cell.contains('卧底') && !cell.contains('平民'));
            if (civIndex >= 0 && undIndex >= 0) {
              tableCivCol = civIndex;
              tableUndCol = undIndex;
              headerDetected = true;
            }
            continue;
          }
          if (!headerDetected && cells.length >= 3 && RegExp(r'^\d+$').hasMatch(cells.first)) {
            tableCivCol = 1;
            tableUndCol = 2;
          }
          if (cells.length > tableCivCol && cells.length > tableUndCol) {
            final ok = collector.addCandidate(
              cells[tableCivCol],
              cells[tableUndCol],
              source: '表格第 $lineNo 行',
              lineNo: lineNo,
              rawLine: rawLine,
            );
            if (ok) {
              usedTable = true;
              continue;
            }
            if (collector.lastSkipRecorded) continue;
          }
        }
      }

      // Tab 分隔
      if (rawLine.contains('\t')) {
        final cells = line.split(RegExp(r'\t+')).map((c) => c.trim()).where((c) => c.isNotEmpty).toList();
        if (cells.length >= 2) {
          final ok = collector.addCandidate(cells[0], cells[1], source: 'TSV 第 $lineNo 行', lineNo: lineNo, rawLine: rawLine);
          if (ok) {
            usedTable = true;
            continue;
          }
          if (collector.lastSkipRecorded) continue;
        }
      }

      // 同行“平民/卧底”标签
      final labeled = _matchBothLabels(line);
      if (labeled != null) {
        final ok = collector.addCandidate(labeled[0], labeled[1], source: '标签第 $lineNo 行', lineNo: lineNo, rawLine: rawLine);
        if (ok) usedLabeled = true;
        pendingCivilian = null;
        continue;
      }

      // 跨行的“平民：xxx” / “卧底：yyy”
      final singleCiv = RegExp(r'^(?:平民词?|平民答案)\s*[:：=]\s*(.+)$').firstMatch(line);
      if (singleCiv != null) {
        pendingCivilian = _cleanWord(singleCiv.group(1)!);
        pendingCivilianLabel = '标签第 $lineNo 行';
        continue;
      }
      final singleUnd = RegExp(r'^(?:卧底词?|卧底答案|卧底阵营)\s*[:：=]\s*(.+)$').firstMatch(line);
      if (singleUnd != null) {
        if (pendingCivilian != null && pendingCivilian.isNotEmpty) {
          final ok = collector.addCandidate(
            pendingCivilian,
            singleUnd.group(1)!,
            source: pendingCivilianLabel ?? '标签第 $lineNo 行',
            lineNo: lineNo,
            rawLine: '$pendingCivilian / ${singleUnd.group(1)}',
          );
          if (ok) usedLabeled = true;
          pendingCivilian = null;
          pendingCivilianLabel = null;
          continue;
        }
        // 没配对的“卧底：”标签行不当作错误
        continue;
      }

      // 通用分隔符词对
      final separated = _splitBySeparator(line);
      if (separated != null) {
        final ok = collector.addCandidate(separated[0], separated[1], source: '第 $lineNo 行', lineNo: lineNo, rawLine: rawLine);
        if (ok) {
          usedSeparator = true;
        } else if (!collector.lastSkipRecorded) {
          collector.skip('第 $lineNo 行无法识别：${_shorten(rawLine)}');
        }
        continue;
      }

      // 空格分隔兜底
      final spaceParts = line.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
      if (spaceParts.length == 2 && _isWordLike(spaceParts[0]) && _isWordLike(spaceParts[1])) {
        final ok = collector.addCandidate(spaceParts[0], spaceParts[1], source: '第 $lineNo 行', lineNo: lineNo, rawLine: rawLine);
        if (ok) usedSpace = true;
        continue;
      }

      // 看起来像数据但无法识别时，记录到忽略清单
      if (_looksLikeDataLine(line)) {
        collector.skip('第 $lineNo 行无法拆成两个词：${_shorten(rawLine)}');
      }
    }

    if (collector.pairs.isEmpty) {
      final reason = collector.skippedLines.isEmpty
          ? ''
          : '\n可能的出错原因：\n${collector.skippedLines.take(3).map((e) => '· $e').join('\n')}';
      throw FormatException('没有识别到有效词对。请每行写一组，例如：\n火锅 - 麻辣烫\n小笼包 - 灌汤包$reason');
    }

    final usedFormats = <String>[];
    if (usedTable) usedFormats.add('表格');
    if (usedLabeled) usedFormats.add('标签');
    if (usedSeparator) usedFormats.add('逐行词对');
    if (usedSpace) usedFormats.add('空格分隔');
    final formatLabel = usedFormats.length == 1 ? usedFormats.first : (usedFormats.isEmpty ? '智能识别' : '混合智能识别');

    return collector.build(detectedName: detectedName ?? _cleanName(fallbackName), formatLabel: formatLabel);
  }

  /// 尝试把一段文本按“标签行 / 分隔符词对”解析并加入收集器。
  static bool _tryAddInlineLine(
    String line,
    _PairCollector collector,
    int lineNo,
    String source,
  ) {
    final cleaned = _stripListMarker(_stripEmphasis(line));
    final labeled = _matchBothLabels(cleaned);
    if (labeled != null) {
      return collector.addCandidate(
        labeled[0],
        labeled[1],
        source: source,
        lineNo: lineNo > 0 ? lineNo : null,
        rawLine: line,
      );
    }
    final separated = _splitBySeparator(cleaned);
    if (separated != null) {
      return collector.addCandidate(
        separated[0],
        separated[1],
        source: source,
        lineNo: lineNo > 0 ? lineNo : null,
        rawLine: line,
      );
    }
    return false;
  }

  static bool _hasExplicitPairShape(String line) {
    return _matchBothLabels(line) != null;
  }

  static bool _looksLikeInstruction(String line) {
    // 只有“句子感”明显的行才当说明文字，避免误伤“说明 - 解释”这类词对
    if (line.length >= 14 && _noiseKeywords.any(line.contains)) return true;
    return false;
  }

  /// 判断一行是否像自然语言句子 / 客套话（而不是词对）。
  static bool _looksLikeSentence(String line) {
    final trimmed = line.trim();
    if (RegExp(r'[。！？!?…]$').hasMatch(trimmed)) return true;
    if (trimmed.length > 22) return true;
    const markers = [
      '适合', '今天', '明天', '昨天', '我们', '你们', '他们', '这是', '那是',
      '可以', '因为', '所以', '但是', '如果', '已经', '正在', '非常', '觉得',
      '希望', '请查收', '帮到你', '祝你', '玩得开心',
    ];
    return markers.any(trimmed.contains);
  }

  static bool _looksLikeDataLine(String line) {
    if (_separatorChars.any(line.contains)) return true;
    return RegExp(r'^(?:[-*•·]|\d{1,2}\s*[.、)）])').hasMatch(line);
  }

  static String _stripEmphasis(String line) {
    return line.replaceAll('**', '').replaceAll('__', '').replaceAll('`', '').trim();
  }

  static String _stripListMarker(String line) {
    var result = line;
    result = result.replaceFirst(RegExp(r'^[-*•·▪◦]\s+'), '');
    result = result.replaceFirst(RegExp(r'^\d{1,2}\s*[.、)）]\s*'), '');
    result = result.replaceFirst(RegExp(r'^[（(]\s*\d{1,2}\s*[)）]\s*'), '');
    result = result.replaceFirst(RegExp(r'^[①-⑩]\s*'), '');
    return result.trim();
  }

  static bool _isTableHeader(List<String> cells) {
    final joined = cells.join(' ');
    if (!(joined.contains('平民') && joined.contains('卧底'))) return false;
    // 表头单元格通常简短且不含分隔符
    return cells.every((cell) => cell.length <= 10);
  }

  static List<String>? _matchBothLabels(String line) {
    final civFirst = RegExp(r'平民词?\s*[:：=]\s*(.+?)\s*[,，;；]?\s*卧底词?\s*[:：=]\s*(.+)$').firstMatch(line);
    if (civFirst != null) {
      return [civFirst.group(1)!, civFirst.group(2)!];
    }
    final undFirst = RegExp(r'卧底词?\s*[:：=]\s*(.+?)\s*[,，;；]?\s*平民词?\s*[:：=]\s*(.+)$').firstMatch(line);
    if (undFirst != null) {
      return [undFirst.group(2)!, undFirst.group(1)!];
    }
    final ab = RegExp(r'^[Aa]\s*[:：]\s*(.+?)\s*[,，;；|]+\s*[Bb]\s*[:：]\s*(.+)$').firstMatch(line);
    if (ab != null) {
      return [ab.group(1)!, ab.group(2)!];
    }
    return null;
  }

  /// 按分隔符把一行拆成两个候选词；拆不出恰好两个部分则返回 null。
  static List<String>? _splitBySeparator(String line) {
    final working = line;
    // 先尝试语义明确的多字符分隔符
    final patterns = <RegExp>[
      RegExp(r'\s+(?:VS\.?|vs\.?|Vs\.?)\s+', caseSensitive: false),
      RegExp(r'\s*(?:<->|->|=>|→|↔)\s*'),
      RegExp(r'\s*[—–]\s*'),
      RegExp(r'\s+-\s+'),
      RegExp(r'\s*[-~～]\s*'),
      RegExp(r'\s*[|｜]\s*'),
      RegExp(r'\s*[/／]\s*'),
      RegExp(r'\s*[;；]\s*'),
      RegExp(r'\s*[,，、]\s*'),
      RegExp(r'\s*[:：]\s*'),
    ];

    for (final pattern in patterns) {
      if (!pattern.hasMatch(working)) continue;
      final parts = working.split(pattern).map((p) => p.trim()).where((p) => p.isNotEmpty).toList();
      if (parts.length != 2) continue;
      // 两侧都必须像“词”：不含空格 / 句读标点，长度不超过 10
      final left = _cleanWord(parts[0]);
      final right = _cleanWord(parts[1]);
      if (!_isWordLike(left) || !_isWordLike(right)) continue;
      // 冒号分隔最容易误伤说明句：左侧是“规则/说明”等词时直接放弃
      if (pattern.pattern.contains('[:：]') && _isNoisePhrase(parts[0])) continue;
      return [left, right];
    }
    return null;
  }

  static bool _isNoisePhrase(String value) {
    final cleaned = value.trim();
    const noise = ['规则', '注意', '要求', '说明', '提示', '备注', '玩法', '格式', '示例', '输出', '主题', '词库名', '词库', '名称', '方法', '答案', '提示词', '任务', '背景', '目标', '原则'];
    return noise.contains(cleaned);
  }

  static bool _isWordLike(String word) {
    if (word.isEmpty || word.length > 10) return false;
    if (RegExp(r'[\s。！？!?；;，,、]').hasMatch(word)) return false;
    return true;
  }

  /// 清理单个词：去掉引号、括号角色标注、首尾标点。
  static String _cleanWord(String raw) {
    var s = raw.trim();
    // 去除整词包裹的强调/引号
    s = s.replaceAll(RegExp(r'^[*_`]+|[*_`]+$'), '');
    // 去掉形如（平民）/ (卧底词) 的标注
    s = s.replaceAll(RegExp(r'\s*[（(]\s*(?:平民词?|卧底词?|白板词?|平民|卧底|白板)\s*[）)]'), '');
    s = s.trim();
    // 去掉首尾的引号、书名号、括号、标点
    const trimChars = ' \t"\'“”‘’《》<>「」『』【】[]（）()。.,，、;；:：!！?？~～-—–|｜/';
    var start = 0;
    var end = s.length;
    while (start < end && trimChars.contains(s[start])) {
      start++;
    }
    while (end > start && trimChars.contains(s[end - 1])) {
      end--;
    }
    s = s.substring(start, end).trim();
    return s;
  }

  static String? _cleanName(String? raw) {
    if (raw == null) return null;
    var s = _stripEmphasis(raw.trim());
    s = s.replaceFirst(RegExp(r'^#+\s*'), '');
    s = s.replaceAll(RegExp(r'[（(]\s*共?\s*\d+\s*(?:组|对|个)?\s*[）)]\s*$'), '');
    s = s.replaceFirst(RegExp(r'^(?:词库名|词库名称|词库|名称|标题|主题|name|title)\s*[:：=]\s*', caseSensitive: false), '');
    const trimChars = ' \t"\'“”‘’《》<>「」『』【】[]（）。.,，、;；:：*_`';
    var start = 0;
    var end = s.length;
    while (start < end && trimChars.contains(s[start])) {
      start++;
    }
    while (end > start && trimChars.contains(s[end - 1])) {
      end--;
    }
    s = s.substring(start, end).trim();
    if (s.isEmpty) return null;
    // 名称过长时截断，避免异常文本污染词库名
    return s.length > 24 ? s.substring(0, 24) : s;
  }

  static String _shorten(String line) {
    final single = line.replaceAll(RegExp(r'\s+'), ' ').trim();
    return single.length > 36 ? '${single.substring(0, 36)}…' : single;
  }
}

class _PairCollector {
  final List<ParsedWordPair> pairs = [];
  final List<String> skippedLines = [];
  final Set<String> _seen = <String>{};
  int duplicateCount = 0;
  bool lastSkipRecorded = false;

  /// 清理并校验一个候选词对。成功加入返回 true；失败返回 false（并在需要时记录原因）。
  bool addCandidate(
    String rawCivilian,
    String rawUndercover, {
    required String source,
    int? lineNo,
    String? rawLine,
  }) {
    lastSkipRecorded = false;
    final civilian = WordBankSmartParser._cleanWord(rawCivilian);
    final undercover = WordBankSmartParser._cleanWord(rawUndercover);
    final prefix = lineNo != null && rawLine != null ? '第 $lineNo 行（${WordBankSmartParser._shorten(rawLine)}）' : source;

    if (civilian.isEmpty || undercover.isEmpty) {
      skip('$prefix：缺少平民词或卧底词');
      lastSkipRecorded = true;
      return false;
    }
    if (!_isValidWord(civilian) || !_isValidWord(undercover)) {
      skip('$prefix：词语过长或包含标点');
      lastSkipRecorded = true;
      return false;
    }
    if (civilian == undercover) {
      skip('$prefix：平民词与卧底词相同');
      lastSkipRecorded = true;
      return false;
    }

    final key = _pairKey(civilian, undercover);
    if (!_seen.add(key)) {
      duplicateCount++;
      lastSkipRecorded = true;
      return false;
    }
    pairs.add(ParsedWordPair(civilian, undercover));
    return true;
  }

  static bool _isValidWord(String word) {
    if (word.isEmpty || word.length > 12) return false;
    if (RegExp(r'[\n\r\t]').hasMatch(word)) return false;
    if (RegExp(r'[。！？!?；;]').hasMatch(word)) return false;
    return true;
  }

  static String _pairKey(String a, String b) {
    // 顺序无关去重：苹果-香蕉 与 香蕉-苹果 视为同一组
    final list = [a, b]..sort();
    return '${list[0]}\u0000${list[1]}';
  }

  void skip(String message) {
    if (skippedLines.length < 30) {
      skippedLines.add(message);
    }
  }

  ParsedBankPreview build({String? detectedName, required String formatLabel}) {
    return ParsedBankPreview(
      detectedName: detectedName,
      pairs: List<ParsedWordPair>.unmodifiable(pairs),
      skippedLines: List<String>.unmodifiable(skippedLines),
      duplicateCount: duplicateCount,
      formatLabel: formatLabel,
    );
  }
}
