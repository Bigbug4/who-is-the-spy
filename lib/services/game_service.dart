import 'dart:math';

import '../models/game_models.dart';
import 'word_pool_service.dart';

/// 一局游戏的完整数据：配置、看词顺序的玩家列表、本局词对。
class GameRound {
  final GameSetup setup;
  final List<Player> players;
  final WordPair wordPair;
  final String bankName;

  const GameRound({
    required this.setup,
    required this.players,
    required this.wordPair,
    required this.bankName,
  });

  String get civilianWord => wordPair.civilian;
  String get undercoverWord => wordPair.undercover;
}

class GameService {
  GameService._();

  /// 给定玩家数时允许的最大普通卧底数（含白板名额约束）。
  static int maxUndercover(int playerCount, {int blankCount = 0}) {
    return ((playerCount - 1) ~/ 2) - blankCount;
  }

  /// 给定卧底数 + 白板数时允许的最少玩家数（保证平民人数严格多于卧底阵营）。
  static int minPlayers(int undercoverCount, {int blankCount = 0}) {
    return (undercoverCount + blankCount) * 2 + 1;
  }

  static void _validate(GameSetup setup) {
    if (setup.playerCount <= 0) {
      throw ArgumentError('playerCount 必须大于 0');
    }
    if (setup.undercoverCount <= 0 || setup.undercoverCount >= setup.playerCount) {
      throw ArgumentError('undercoverCount 必须在 1 到 playerCount-1 之间');
    }
    if (setup.blankCount < 0 || setup.blankCount > 1) {
      throw ArgumentError('blankCount 只能是 0 或 1');
    }
    if (setup.playerCount < setup.totalBadCount * 2 + 1) {
      throw ArgumentError('玩家数不足：需要至少 ${setup.totalBadCount * 2 + 1} 人才能保证平民多于卧底阵营');
    }
  }

  /// 生成一局游戏（从词库随机抽词、随机分配身份、可打乱看词顺序）。
  static Future<GameRound> createRound(GameSetup setup, {Random? random}) async {
    _validate(setup);
    final rng = random ?? Random();

    final banks = await WordPoolService.loadBanks();
    final bank = banks.where((item) => item.id == setup.wordBankId).firstOrNull;
    if (bank == null) {
      throw StateError('未找到词库：${setup.wordBankId}');
    }
    if (!bank.enabled) {
      throw StateError('所选词库未启用：${bank.name}');
    }
    if (bank.entries.isEmpty) {
      throw StateError('词库为空：${bank.name}');
    }

    final wordPair = bank.entries[rng.nextInt(bank.entries.length)];

    // 玩家名单（空名回退为“玩家N”）
    final names = List<String>.generate(setup.playerCount, (index) {
      final raw = index < setup.playerNames.length ? setup.playerNames[index].trim() : '';
      return raw.isEmpty ? '玩家${index + 1}' : raw;
    });

    // 随机抽取卧底阵营名额：普通卧底 + 白板
    final indices = List<int>.generate(setup.playerCount, (i) => i)..shuffle(rng);
    final badIndices = indices.take(setup.totalBadCount).toList();
    final undercoverIds = badIndices.take(setup.undercoverCount).toSet();
    final blankIds = badIndices.skip(setup.undercoverCount).take(setup.blankCount).toSet();

    final players = List<Player>.generate(setup.playerCount, (index) {
      if (undercoverIds.contains(index)) {
        return Player(
          id: index,
          name: names[index],
          role: GameRole.undercover,
          word: wordPair.undercover,
        );
      }
      if (blankIds.contains(index)) {
        return Player(
          id: index,
          name: names[index],
          role: GameRole.blank,
          word: '',
        );
      }
      return Player(
        id: index,
        name: names[index],
        role: GameRole.civilian,
        word: wordPair.civilian,
      );
    });

    final viewingOrder = List<Player>.of(players);
    if (setup.randomizeOrder) {
      viewingOrder.shuffle(rng);
    }

    return GameRound(
      setup: setup,
      players: viewingOrder,
      wordPair: wordPair,
      bankName: bank.name,
    );
  }

  /// 兼容旧接口：只返回看词顺序的玩家列表。
  static Future<List<Player>> createPlayersFromWordPool(
    int playerCount,
    int undercoverCount, {
    required String wordBankId,
    int blankCount = 0,
    List<String>? playerNames,
    bool shuffleOrder = false,
  }) async {
    final round = await createRound(
      GameSetup(
        playerCount: playerCount,
        undercoverCount: undercoverCount,
        blankCount: blankCount,
        wordBankId: wordBankId,
        playerNames: playerNames ?? const [],
        randomizeOrder: shuffleOrder,
      ),
    );
    return round.players;
  }

  /// 统计本轮票数：返回最高票及并列情况（只统计存活玩家的正票数）。
  static VoteOutcome tallyVotes(List<Player> players, Map<int, int> votesByPlayerId) {
    final aliveIds = players.where((p) => p.isAlive).map((p) => p.id).toSet();
    var topVotes = 0;
    final topIds = <int>[];

    votesByPlayerId.forEach((id, votes) {
      if (!aliveIds.contains(id) || votes <= 0) return;
      if (votes > topVotes) {
        topVotes = votes;
        topIds
          ..clear()
          ..add(id);
      } else if (votes == topVotes) {
        topIds.add(id);
      }
    });

    return VoteOutcome(
      topVotes: topVotes,
      topPlayerIds: List<int>.unmodifiable(topIds),
      hasVotes: topIds.isNotEmpty,
    );
  }

  /// 胜负判定：卧底阵营全部出局 → 平民胜；存活平民 <= 存活卧底阵营 → 卧底胜。
  static GameStatus evaluateStatus(List<Player> players) {
    final aliveCivilian =
        players.where((p) => p.isAlive && p.role == GameRole.civilian).length;
    final aliveBad =
        players.where((p) => p.isAlive && p.role.isUndercoverCamp).length;

    if (aliveBad == 0) {
      return const GameStatus(isOver: true, civiliansWin: true);
    }
    if (aliveCivilian <= aliveBad) {
      return const GameStatus(isOver: true, civiliansWin: false);
    }
    return GameStatus.running;
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
