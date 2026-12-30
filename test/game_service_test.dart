import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uncover_agent/models/game_models.dart';
import 'package:uncover_agent/services/game_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const bankId = 'default:assets/wordbanks/日常.toml';

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  GameSetup buildSetup({
    int players = 6,
    int undercover = 1,
    int blank = 0,
    bool randomize = false,
    List<String> names = const [],
  }) {
    return GameSetup(
      playerCount: players,
      undercoverCount: undercover,
      blankCount: blank,
      wordBankId: bankId,
      wordBankName: '日常 · 简单',
      randomizeOrder: randomize,
      playerNames: names,
    );
  }

  group('GameService.createRound', () {
    test('正确分配平民/卧底/白板的词与昵称', () async {
      final round = await GameService.createRound(
        buildSetup(
          players: 6,
          undercover: 1,
          blank: 1,
          names: ['阿明', '小红', '大壮', '小美', '老王', '阿杰'],
        ),
        random: Random(7),
      );

      expect(round.players.length, 6);
      expect(round.civilianWord, isNotEmpty);
      expect(round.undercoverWord, isNotEmpty);
      expect(round.civilianWord, isNot(round.undercoverWord));
      expect(round.bankName, contains('日常'));

      final sorted = [...round.players]..sort((a, b) => a.id.compareTo(b.id));
      expect(sorted.map((p) => p.name).toList(), ['阿明', '小红', '大壮', '小美', '老王', '阿杰']);
      expect(sorted.map((p) => p.id).toList(), [0, 1, 2, 3, 4, 5]);

      final undercovers = round.players.where((p) => p.role == GameRole.undercover).toList();
      final blanks = round.players.where((p) => p.role == GameRole.blank).toList();
      final civilians = round.players.where((p) => p.role == GameRole.civilian).toList();

      expect(undercovers.length, 1);
      expect(blanks.length, 1);
      expect(civilians.length, 4);

      expect(undercovers.single.word, round.undercoverWord);
      expect(blanks.single.word, isEmpty);
      expect(civilians.every((p) => p.word == round.civilianWord), isTrue);
      expect(round.players.every((p) => p.isAlive), isTrue);
    });

    test('未填写昵称时回退为玩家N', () async {
      final round = await GameService.createRound(
        buildSetup(players: 4, names: ['', '小红']),
        random: Random(1),
      );
      final sorted = [...round.players]..sort((a, b) => a.id.compareTo(b.id));
      expect(sorted.map((p) => p.name).toList(), ['玩家1', '小红', '玩家3', '玩家4']);
    });

    test('randomizeOrder 只改变看词顺序，不改变身份与昵称的绑定', () async {
      final fixed = await GameService.createRound(
        buildSetup(
          players: 8,
          undercover: 2,
          names: ['A', 'B', 'C', 'D', 'E', 'F', 'G', 'H'],
        ),
        random: Random(11),
      );
      final shuffled = await GameService.createRound(
        buildSetup(
          players: 8,
          undercover: 2,
          randomize: true,
          names: ['A', 'B', 'C', 'D', 'E', 'F', 'G', 'H'],
        ),
        random: Random(11),
      );

      expect(shuffled.players.map((p) => p.id).toSet(), {0, 1, 2, 3, 4, 5, 6, 7});
      expect(shuffled.players.map((p) => p.id).toList(), isNot([0, 1, 2, 3, 4, 5, 6, 7]));
      expect(shuffled.players.where((p) => p.role == GameRole.undercover).length, 2);
      expect(shuffled.players.where((p) => p.role == GameRole.civilian).length, 6);

      const names = ['A', 'B', 'C', 'D', 'E', 'F', 'G', 'H'];
      for (final player in shuffled.players) {
        expect(player.name, names[player.id]);
      }
      // 同一随机种子下，身份分配与固定顺序时一致（先分身份，后打乱看词顺序）
      for (final player in shuffled.players) {
        final sameId = fixed.players.firstWhere((p) => p.id == player.id);
        expect(player.role, sameId.role);
      }
    });

    test('玩家人数不足、白板数量非法时抛出 ArgumentError', () async {
      expect(
        () => GameService.createRound(buildSetup(players: 4, undercover: 1, blank: 1)),
        throwsArgumentError,
      );
      expect(
        () => GameService.createRound(buildSetup(players: 6, undercover: 1, blank: 2)),
        throwsArgumentError,
      );
      await expectLater(
        GameService.createRound(buildSetup(players: 3, undercover: 1)),
        completes,
      );
    });

    test('词库不存在或未启用时抛出 StateError', () async {
      final missing = buildSetup().copyWith(wordBankId: 'default:not-exists.toml');
      await expectLater(GameService.createRound(missing), throwsA(isA<StateError>()));
    });
  });

  group('GameService.tallyVotes', () {
    List<Player> samplePlayers() => [
          Player(id: 0, name: 'A', role: GameRole.civilian, word: 'x'),
          Player(id: 1, name: 'B', role: GameRole.undercover, word: 'y'),
          Player(id: 2, name: 'C', role: GameRole.civilian, word: 'x'),
          Player(id: 3, name: 'D', role: GameRole.civilian, word: 'x', isAlive: false),
        ];

    test('没有票数时 hasVotes 为 false', () {
      final outcome = GameService.tallyVotes(samplePlayers(), {});
      expect(outcome.hasVotes, isFalse);
      expect(outcome.isTie, isFalse);
      expect(outcome.hasWinner, isFalse);
      expect(outcome.eliminatedPlayerId, isNull);
    });

    test('唯一最高票可以淘汰', () {
      final outcome = GameService.tallyVotes(samplePlayers(), {0: 1, 1: 3, 2: 1});
      expect(outcome.hasVotes, isTrue);
      expect(outcome.isTie, isFalse);
      expect(outcome.hasWinner, isTrue);
      expect(outcome.eliminatedPlayerId, 1);
      expect(outcome.topVotes, 3);
    });

    test('最高票并列时判定为平票，需要重投', () {
      final outcome = GameService.tallyVotes(samplePlayers(), {0: 2, 1: 2, 2: 1});
      expect(outcome.isTie, isTrue);
      expect(outcome.hasWinner, isFalse);
      expect(outcome.topPlayerIds, [0, 1]);
      expect(outcome.topVotes, 2);
    });

    test('忽略已出局玩家与 0 票、负票', () {
      final outcome = GameService.tallyVotes(samplePlayers(), {3: 5, 0: 0, 1: 1});
      expect(outcome.hasWinner, isTrue);
      expect(outcome.eliminatedPlayerId, 1);
      expect(outcome.topVotes, 1);
    });
  });

  group('GameService.evaluateStatus', () {
    test('卧底阵营全部出局 → 平民胜', () {
      final players = [
        Player(id: 0, name: 'A', role: GameRole.civilian, word: 'x'),
        Player(id: 1, name: 'B', role: GameRole.undercover, word: 'y', isAlive: false),
        Player(id: 2, name: 'C', role: GameRole.blank, word: '', isAlive: false),
      ];
      final status = GameService.evaluateStatus(players);
      expect(status.isOver, isTrue);
      expect(status.civiliansWin, isTrue);
    });

    test('存活平民不多于存活卧底阵营 → 卧底胜（白板计入卧底阵营）', () {
      final players = [
        Player(id: 0, name: 'A', role: GameRole.civilian, word: 'x'),
        Player(id: 1, name: 'B', role: GameRole.blank, word: ''),
        Player(id: 2, name: 'C', role: GameRole.civilian, word: 'x', isAlive: false),
      ];
      final status = GameService.evaluateStatus(players);
      expect(status.isOver, isTrue);
      expect(status.civiliansWin, isFalse);
    });

    test('游戏进行中', () {
      final players = [
        Player(id: 0, name: 'A', role: GameRole.civilian, word: 'x'),
        Player(id: 1, name: 'B', role: GameRole.civilian, word: 'x'),
        Player(id: 2, name: 'C', role: GameRole.undercover, word: 'y'),
      ];
      final status = GameService.evaluateStatus(players);
      expect(status.isOver, isFalse);
      expect(status.civiliansWin, isNull);
    });
  });

  test('人数边界计算：maxUndercover / minPlayers 考虑白板名额', () {
    expect(GameService.maxUndercover(4), 1);
    expect(GameService.maxUndercover(5), 2);
    expect(GameService.maxUndercover(12), 5);
    expect(GameService.maxUndercover(4, blankCount: 1), 0);
    expect(GameService.maxUndercover(5, blankCount: 1), 1);

    expect(GameService.minPlayers(1), 3);
    expect(GameService.minPlayers(1, blankCount: 1), 5);
    expect(GameService.minPlayers(2, blankCount: 1), 7);
  });
}
