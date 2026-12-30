/// 身份：civilian-平民，undercover-卧底，blank-白板（没有词，属于卧底阵营）。
enum GameRole { civilian, undercover, blank }

extension GameRoleX on GameRole {
  String get label {
    switch (this) {
      case GameRole.civilian:
        return '平民';
      case GameRole.undercover:
        return '卧底';
      case GameRole.blank:
        return '白板';
    }
  }

  /// 卧底阵营（含白板）。
  bool get isUndercoverCamp => this != GameRole.civilian;

  /// 该身份是否有词。白板没有词。
  bool get hasWord => this != GameRole.blank;
}

class Player {
  final int id; // 玩家编号（从 0 开始，与初始名单顺序一致）
  final String name;
  final GameRole role;
  final String word;
  bool isAlive;

  Player({
    required this.id,
    required this.name,
    required this.role,
    required this.word,
    this.isAlive = true,
  });

  Player copy() {
    return Player(id: id, name: name, role: role, word: word, isAlive: isAlive);
  }

  Player copyWith({
    String? name,
    GameRole? role,
    String? word,
    bool? isAlive,
  }) {
    return Player(
      id: id,
      name: name ?? this.name,
      role: role ?? this.role,
      word: word ?? this.word,
      isAlive: isAlive ?? this.isAlive,
    );
  }
}

/// 一局游戏的配置（从设置页传递到看词 / 投票 / 结算）。
class GameSetup {
  final int playerCount;
  final int undercoverCount;

  /// 白板人数：0 或 1。白板占用卧底阵营名额，没有词。
  final int blankCount;
  final String wordBankId;
  final String wordBankName;
  final bool revealRoleOnElimination;

  /// 看词顺序是否随机打乱。
  final bool randomizeOrder;

  /// 玩家昵称（长度可小于 playerCount，不足时回退为“玩家N”）。
  final List<String> playerNames;

  const GameSetup({
    required this.playerCount,
    required this.undercoverCount,
    this.blankCount = 0,
    required this.wordBankId,
    this.wordBankName = '',
    this.revealRoleOnElimination = true,
    this.randomizeOrder = true,
    this.playerNames = const [],
  });

  /// 卧底阵营总人数（普通卧底 + 白板）。
  int get totalBadCount => undercoverCount + blankCount;

  /// 平民人数。
  int get civilianCount => playerCount - totalBadCount;

  GameSetup copyWith({
    int? playerCount,
    int? undercoverCount,
    int? blankCount,
    String? wordBankId,
    String? wordBankName,
    bool? revealRoleOnElimination,
    bool? randomizeOrder,
    List<String>? playerNames,
  }) {
    return GameSetup(
      playerCount: playerCount ?? this.playerCount,
      undercoverCount: undercoverCount ?? this.undercoverCount,
      blankCount: blankCount ?? this.blankCount,
      wordBankId: wordBankId ?? this.wordBankId,
      wordBankName: wordBankName ?? this.wordBankName,
      revealRoleOnElimination: revealRoleOnElimination ?? this.revealRoleOnElimination,
      randomizeOrder: randomizeOrder ?? this.randomizeOrder,
      playerNames: playerNames ?? this.playerNames,
    );
  }
}

/// 一轮投票的结算结果（用于平票重投判断）。
class VoteOutcome {
  /// 最高票数。
  final int topVotes;

  /// 最高票玩家 id（可能多人并列）。
  final List<int> topPlayerIds;

  /// 本次是否有任何有效票数。
  final bool hasVotes;

  const VoteOutcome({
    required this.topVotes,
    required this.topPlayerIds,
    required this.hasVotes,
  });

  /// 是否平票（最高票并列且票数 > 0）。
  bool get isTie => hasVotes && topPlayerIds.length > 1;

  /// 是否可以淘汰（存在唯一最高票）。
  bool get hasWinner => hasVotes && topPlayerIds.length == 1;

  int? get eliminatedPlayerId => hasWinner ? topPlayerIds.first : null;
}

/// 单轮投票记录（展示“投票记录”用）。
class VoteRoundRecord {
  final int round;
  final Map<int, int> votesByPlayerId;

  /// 本轮结果：eliminated 淘汰某位玩家；tie 平票重投。
  final bool isTie;
  final int? eliminatedPlayerId;
  final GameRole? eliminatedRole;

  const VoteRoundRecord({
    required this.round,
    required this.votesByPlayerId,
    required this.isTie,
    this.eliminatedPlayerId,
    this.eliminatedRole,
  });
}

/// 本局势力的胜负判定。
class GameStatus {
  final bool isOver;
  final bool? civiliansWin;

  const GameStatus({required this.isOver, this.civiliansWin});

  static const GameStatus running = GameStatus(isOver: false);
}
