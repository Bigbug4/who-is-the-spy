/// 搞笑音效「场景 — 音效 — 可配置资源路径」目录。
///
/// 组织方式：
///   - [SoundCue]  ：场景（游戏里什么时候响），带默认音量与分组；
///   - [SoundClip] ：某场景在某套音效包里的资源路径（`assets/sounds/packs/<pack>/<cue>.wav`）与增益；
///   - [SoundPack] ：一套风格音效包（名称、介绍、许可声明、场景→资源映射）；
///   - [SoundPacks]：内置音效包注册表（新增风格只需在这里追加一套，并在
///                   `tool/gen_sound_packs.py` 或外部素材目录放入对应文件）。
///
/// 替换 / 扩展：
///   1. 换素材：保持文件名与路径不变，直接覆盖对应 wav（或用 App 内「音效设置 → 替换」
///      为单个场景指定本地音频文件，无需改代码）；
///   2. 加场景：在 [SoundCue] 追加枚举值，在每套 [SoundPack.clips] 补一条映射；
///   3. 加整包：把新素材放在 `assets/sounds/packs/<id>/`，在 [SoundPacks.all] 追加 [SoundPack]；
///   4. 若引入第三方素材（如 Pixabay CC0、Kevin MacLeod CC BY 4.0），请把署名信息写入
///      对应 [SoundPack.credits]，App「音效与关于」页会原样展示。
library;

/// 音效分组（用于「音效与关于」页分区展示）。
enum SoundCategory {
  ui('界面反馈'),
  elimination('名场面 · 淘汰'),
  result('名场面 · 结局');

  const SoundCategory(this.label);

  final String label;
}

/// 游戏音效场景（cue）。枚举名即默认文件名 `<id>.wav`。
enum SoundCue {
  tap('tap', '轻点按钮', '按钮点击、加票减票、人数加减', 0.32, SoundCategory.ui),
  shuffle('shuffle', '洗牌发牌', '进入看词页发牌时', 0.46, SoundCategory.ui),
  flip('flip', '翻牌看词', '翻看自己的底牌时', 0.55, SoundCategory.ui),
  next('next', '下一位', '看词后切到下一位玩家', 0.42, SoundCategory.ui),
  confirm('confirm', '确认 / 开始', '开始游戏、保存词库、复制提示词等确认操作', 0.5, SoundCategory.ui),
  tick('tick', '倒计时滴答', '发言计时最后 5 秒', 0.3, SoundCategory.ui),
  timerEnd('timerEnd', '发言时间到', '发言计时归零', 0.56, SoundCategory.ui),
  eliminateCivilian('eliminateCivilian', '错杀平民', '投票淘汰的是平民——尴尬反差“哇哇哇哇啊～”', 0.72, SoundCategory.elimination),
  eliminateUndercover('eliminateUndercover', '卧底出局', '投票淘汰的是卧底——抓到了的欠揍得意', 0.64, SoundCategory.elimination),
  eliminateBlank('eliminateBlank', '白板出局', '投票淘汰的是白板——疑惑与泄气', 0.62, SoundCategory.elimination),
  tie('tie', '平票重投', '投票出现平票', 0.62, SoundCategory.elimination),
  winCivilian('winCivilian', '平民胜利', '结算页：平民阵营获胜——吵闹喜庆（带点跑调）', 0.76, SoundCategory.result),
  winUndercover('winUndercover', '卧底胜利', '结算页：卧底阵营获胜——鬼祟潜行接夸张揭晓', 0.8, SoundCategory.result);

  const SoundCue(this.id, this.label, this.scene, this.volume, this.category);

  /// 存储键与默认文件名（不含扩展名）。
  final String id;

  /// 中文场景名。
  final String label;

  /// 什么时候会响。
  final String scene;

  /// 默认播放音量（0–1，实际播放再乘上 [SoundClip.gain] 与全局音量系数）。
  final double volume;

  final SoundCategory category;

  static SoundCue? byId(String id) {
    for (final cue in SoundCue.values) {
      if (cue.id == id) return cue;
    }
    return null;
  }
}

/// 单个场景在某套音效包中的资源描述。
class SoundClip {
  /// 相对 `assets/` 的路径，如 `sounds/packs/classic/tie.wav`。
  final String asset;

  /// 响度增益（不同音源响度不同时用于配平，默认 1.0）。
  final double gain;

  const SoundClip(this.asset, {this.gain = 1.0});

  String get fileName => asset.split('/').last;

  double effectiveVolume(SoundCue cue) => (cue.volume * gain).clamp(0.0, 1.0);
}

/// 一套风格音效包。
class SoundPack {
  final String id;

  /// 展示名称，如「经典整活」。
  final String name;

  /// 一个 emoji，用于卡片展示。
  final String emoji;

  /// 一句话卖点。
  final String tagline;

  /// 详细风格说明（2–3 句）。
  final String description;

  /// 许可声明。
  final String license;

  /// 作者 / 素材来源说明。
  final String credits;

  /// 选中该包时「试听」默认播放的场景。
  final SoundCue previewCue;

  /// 场景 → 资源映射（必须覆盖 [SoundCue] 全部值）。
  final Map<SoundCue, SoundClip> clips;

  const SoundPack({
    required this.id,
    required this.name,
    required this.emoji,
    required this.tagline,
    required this.description,
    required this.license,
    required this.credits,
    required this.previewCue,
    required this.clips,
  });

  SoundClip clipFor(SoundCue cue) => clips[cue] ?? SoundPacks.fallbackClip(cue);

  /// 该包在磁盘上的目录（相对 `assets/`）。
  String get assetDir => 'sounds/packs/$id';
}

String _asset(String pack, SoundCue cue) => 'sounds/packs/$pack/${cue.id}.wav';

Map<SoundCue, SoundClip> _uniformClips(String pack, {Map<SoundCue, double> gains = const {}}) {
  return {
    for (final cue in SoundCue.values) cue: SoundClip(_asset(pack, cue), gain: gains[cue] ?? 1.0),
  };
}

/// 内置音效包注册表。
class SoundPacks {
  SoundPacks._();

  static const String defaultPackId = 'classic';

  /// 默认回退：找不到某场景时用经典包的同名资源。
  static SoundClip fallbackClip(SoundCue cue) =>
      SoundClip('sounds/packs/$defaultPackId/${cue.id}.wav');

  /// 经典整活（默认）：长号、卡祖笛、滑哨、弹簧，主打尴尬反差。
  static final SoundPack classic = SoundPack(
    id: 'classic',
    name: '经典整活',
    emoji: '🫠',
    tagline: '长号哀嚎 · 卡祖笛吹号 · 弹簧乱弹',
    description: '最“整活”的一套：错杀平民直接奏响沧桑长号，平民胜利是跑调的卡祖笛欢庆号角，'
        '卧底胜利先鬼祟拨弦再一记夸张的“DUN DUN DUNNNN”。',
    license: '原创合成 · CC0（可自由使用，无需署名）',
    credits: '由 tool/gen_sound_packs.py 用纯数学波形合成，不含任何第三方采样。',
    previewCue: SoundCue.eliminateCivilian,
    clips: _uniformClips('classic'),
  );

  /// 街机 8-bit：方波 + 三角波，复古游戏机味。
  static final SoundPack retro = SoundPack(
    id: 'retro',
    name: '街机 8-bit',
    emoji: '👾',
    tagline: '红白机方波 · 游戏结束音 · 道具获得',
    description: '整局像在打老游戏：错杀平民是“Game Over”下行琶音，卧底出局是道具获得小号角，'
        '卧底胜利用低音贝斯潜行再接不协和和弦。',
    license: '原创合成 · CC0（可自由使用，无需署名）',
    credits: '由 tool/gen_sound_packs.py 用纯数学波形合成，不含任何第三方采样。',
    previewCue: SoundCue.eliminateCivilian,
    clips: _uniformClips('retro', gains: {
      // 方波 RMS 偏高，压一点避免在手机扬声器上过于刺耳
      SoundCue.confirm: 0.82,
      SoundCue.flip: 0.85,
      SoundCue.timerEnd: 0.72,
      SoundCue.eliminateCivilian: 0.62,
      SoundCue.eliminateUndercover: 0.64,
      SoundCue.eliminateBlank: 0.64,
      SoundCue.tick: 0.85,
    }),
  );

  /// 戏精大片：定音鼓、铜管、弦乐颤音，浮夸歌剧感。
  static final SoundPack drama = SoundPack(
    id: 'drama',
    name: '戏精大片',
    emoji: '🎭',
    tagline: '悲情歌剧 · 皇家号角 · 惊悚悬疑',
    description: '把一局桌游演成年度大戏：错杀平民是浮夸的歌剧式“噢～～”下行滑音，'
        '卧底胜利由弦乐颤音半音爬升铺垫，再砸下定音鼓与铜管。',
    license: '原创合成 · CC0（可自由使用，无需署名）',
    credits: '由 tool/gen_sound_packs.py 用纯数学波形合成，不含任何第三方采样。',
    previewCue: SoundCue.eliminateCivilian,
    clips: _uniformClips('drama', gains: {
      SoundCue.next: 0.7,
      SoundCue.confirm: 0.9,
    }),
  );

  static final List<SoundPack> all = [classic, retro, drama];

  static SoundPack byId(String? id) {
    for (final pack in all) {
      if (pack.id == id) return pack;
    }
    return classic;
  }
}
