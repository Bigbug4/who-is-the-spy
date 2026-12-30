import 'dart:async';

import 'package:flutter/material.dart';

import '../models/game_models.dart';
import '../services/game_service.dart';
import '../services/sound_service.dart';
import '../theme/app_theme.dart';
import '../utils/page_transitions.dart';
import '../widgets/common/app_background.dart';
import '../widgets/common/glass_card.dart';
import '../widgets/common/gradient_button.dart';
import '../widgets/common/sound_toggle_button.dart';
import 'result_screen.dart';

class VoteScreen extends StatefulWidget {
  final GameRound round;
  final GameSetup setup;

  const VoteScreen({
    super.key,
    required this.round,
    required this.setup,
  });

  @override
  State<VoteScreen> createState() => _VoteScreenState();
}

class _VoteScreenState extends State<VoteScreen> {
  late List<Player> _players;
  final Map<int, int> _votes = <int, int>{};
  final List<VoteRoundRecord> _history = <VoteRoundRecord>[];
  int _roundNo = 1;
  bool _settling = false;

  @override
  void initState() {
    super.initState();
    _players = widget.round.players.map((p) => p.copy()).toList();
  }

  List<Player> get _aliveSorted {
    return _players.where((p) => p.isAlive).toList()..sort((a, b) => a.id.compareTo(b.id));
  }

  Player? _findById(int id) {
    for (final p in _players) {
      if (p.id == id) return p;
    }
    return null;
  }

  String _nameOf(int id) => _findById(id)?.name ?? '玩家';

  void _addVote(int playerId) {
    if (_settling) return;
    setState(() {
      _votes[playerId] = (_votes[playerId] ?? 0) + 1;
    });
    SoundService.play(SoundCue.tap, haptic: true);
  }

  void _removeVote(int playerId) {
    if (_settling) return;
    final current = _votes[playerId] ?? 0;
    if (current <= 0) return;
    setState(() {
      if (current == 1) {
        _votes.remove(playerId);
      } else {
        _votes[playerId] = current - 1;
      }
    });
    SoundService.play(SoundCue.tap, haptic: true);
  }

  void _clearVotes() {
    if (_votes.isEmpty) return;
    setState(_votes.clear);
    SoundService.play(SoundCue.tap, haptic: true);
  }

  Future<void> _settleVotes() async {
    if (_settling) return;
    final outcome = GameService.tallyVotes(_players, _votes);
    if (!outcome.hasVotes) {
      _showSnack('还没有票数，先点击玩家卡片计票');
      return;
    }

    setState(() => _settling = true);
    try {
      if (outcome.isTie) {
        await _handleTie(outcome);
        return;
      }

      final eliminatedId = outcome.eliminatedPlayerId!;
      final eliminated = _findById(eliminatedId)!;
      setState(() {
        _players = _players
            .map((p) => p.id == eliminatedId ? p.copyWith(isAlive: false) : p)
            .toList();
        _history.add(
          VoteRoundRecord(
            round: _roundNo,
            votesByPlayerId: Map<int, int>.of(_votes),
            isTie: false,
            eliminatedPlayerId: eliminatedId,
            eliminatedRole: eliminated.role,
          ),
        );
        _votes.clear();
        _roundNo += 1;
        // 结果弹窗期间先结束按钮 loading，避免后台一直转圈
        _settling = false;
      });

      SoundService.heavyImpact();
      // 名场面音效：按出局者身份选不同“整活”反馈（错杀平民/抓到卧底/白板出局）
      SoundService.play(_eliminationCue(eliminated.role));
      if (!mounted) return;
      await _showEliminationDialog(eliminated, outcome.topVotes);
      if (!mounted) return;

      final status = GameService.evaluateStatus(_players);
      if (status.isOver) {
        _goResult(status.civiliansWin ?? false);
      }
    } finally {
      if (mounted) setState(() => _settling = false);
    }
  }

  SoundCue _eliminationCue(GameRole role) {
    switch (role) {
      case GameRole.civilian:
        return SoundCue.eliminateCivilian;
      case GameRole.undercover:
        return SoundCue.eliminateUndercover;
      case GameRole.blank:
        return SoundCue.eliminateBlank;
    }
  }

  Future<void> _handleTie(VoteOutcome outcome) async {
    final names = outcome.topPlayerIds.map(_nameOf).join('、');
    setState(() {
      _history.add(
        VoteRoundRecord(
          round: _roundNo,
          votesByPlayerId: Map<int, int>.of(_votes),
          isTie: true,
        ),
      );
      _votes.clear();
      _roundNo += 1;
      _settling = false;
    });

    SoundService.heavyImpact();
    SoundService.play(SoundCue.tie);
    if (!mounted) return;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.balance_rounded, color: AppColors.primary),
            SizedBox(width: 8),
            Expanded(child: Text('平票！进入重投')),
          ],
        ),
        content: Text('$names 各得 ${outcome.topVotes} 票，本轮无人淘汰。\n请讨论后再投一次。'),
        actions: [
          const SoundToggleButton(compact: true),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('重新投票'),
          ),
        ],
      ),
    );
  }

  Future<void> _showEliminationDialog(Player eliminated, int votes) async {
    final reveal = widget.setup.revealRoleOnElimination;
    final roleColor = AppColors.roleColor(eliminated.role);

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: Text(reveal ? '${eliminated.name} 出局' : '${eliminated.name} 已淘汰'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (reveal) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                decoration: BoxDecoration(
                  color: roleColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: roleColor.withValues(alpha: 0.5)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      eliminated.role == GameRole.blank
                          ? Icons.style_rounded
                          : eliminated.role == GameRole.undercover
                              ? Icons.theater_comedy_rounded
                              : Icons.person_rounded,
                      color: roleColor,
                      size: 22,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '身份：${eliminated.role.label}',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: roleColor,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Text(
                _eliminationFlavor(eliminated.role),
                textAlign: TextAlign.center,
              ),
            ] else
              Text(
                '本轮获得 $votes 票，票数最高被淘汰。\n身份将在游戏结算时统一公布。',
                textAlign: TextAlign.center,
              ),
          ],
        ),
        actions: [
          const SoundToggleButton(compact: true),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(reveal ? '继续' : '知道了'),
          ),
        ],
      ),
    );
  }

  String _eliminationFlavor(GameRole role) {
    switch (role) {
      case GameRole.undercover:
        return '卧底阵营又少了一人，好人离胜利更近了。';
      case GameRole.civilian:
        return '哎呀，误伤了平民！真正的卧底还藏在人群里。';
      case GameRole.blank:
        return '白板被识破了，他连自己的词都没有。';
    }
  }

  void _goResult(bool civiliansWin) {
    final sorted = List<Player>.of(_players)..sort((a, b) => a.id.compareTo(b.id));
    Navigator.of(context).pushReplacement(
      appRoute(
        ResultScreen(
          players: sorted,
          setup: widget.setup,
          wordPair: widget.round.wordPair,
          bankName: widget.round.bankName,
          history: List<VoteRoundRecord>.unmodifiable(_history),
          civiliansWin: civiliansWin,
        ),
      ),
    );
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // ---------------------------------------------------------------------------
  // 弹层：投票记录 / 发言计时 / 忘词回看
  // ---------------------------------------------------------------------------

  Future<void> _showHistory() async {
    final records = List<VoteRoundRecord>.of(_history);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.68),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.fact_check_outlined, size: 19, color: AppColors.violet),
                  SizedBox(width: 8),
                  Text('投票记录', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                ],
              ),
              const SizedBox(height: 12),
              if (records.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: Text('还没有投票记录', style: TextStyle(color: AppColors.textFaint)),
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: records.length,
                    separatorBuilder: (_, _) => const Divider(height: 20),
                    itemBuilder: (context, index) {
                      final record = records[records.length - 1 - index];
                      final detail = record.votesByPlayerId.entries
                          .where((e) => e.value > 0)
                          .toList()
                        ..sort((a, b) => b.value.compareTo(a.value));
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 30,
                            height: 30,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: AppColors.violet.withValues(alpha: 0.16),
                              shape: BoxShape.circle,
                            ),
                            child: Text(
                              '${record.round}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: AppColors.violet,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  record.isTie
                                      ? '第 ${record.round} 轮 · 平票重投'
                                      : '第 ${record.round} 轮 · 淘汰 ${_nameOf(record.eliminatedPlayerId ?? -1)}'
                                          '${record.eliminatedRole != null ? '（${record.eliminatedRole!.label}）' : ''}',
                                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  detail.map((e) => '${_nameOf(e.key)} ${e.value} 票').join(' · '),
                                  style: const TextStyle(fontSize: 12, color: AppColors.textDim, height: 1.4),
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showSpeakerTimer() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _SpeakerTimerSheet(),
    );
  }

  Future<void> _showForgotWord() async {
    final alive = _aliveSorted;
    if (alive.isEmpty) {
      _showSnack('当前没有可查看词汇的玩家');
      return;
    }

    final selected = await showModalBottomSheet<Player>(
      context: context,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  children: [
                    Icon(Icons.visibility_outlined, size: 19, color: AppColors.secondary),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text('忘词回看', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    ),
                    Text('按住才显示 · 防偷看', style: TextStyle(fontSize: 11.5, color: AppColors.textFaint)),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: alive.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final player = alive[index];
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                      leading: _NameAvatar(name: player.name),
                      title: Text(player.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      trailing: const Icon(Icons.touch_app_outlined, color: AppColors.textFaint, size: 20),
                      onTap: () => Navigator.pop(sheetContext, player),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (selected == null || !mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => _HoldToRevealDialog(player: selected),
    );
  }

  @override
  Widget build(BuildContext context) {
    final alive = _aliveSorted;
    final deadCount = _players.length - alive.length;
    final hasVotes = _votes.values.any((v) => v > 0);

    return AppBackground(
      glowA: AppColors.danger,
      glowB: AppColors.violet,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('投票淘汰'),
          actions: [
            IconButton(
              tooltip: '投票记录',
              onPressed: _showHistory,
              icon: const Icon(Icons.fact_check_outlined),
            ),
            IconButton(
              tooltip: '发言计时',
              onPressed: _showSpeakerTimer,
              icon: const Icon(Icons.timer_outlined),
            ),
            IconButton(
              tooltip: '忘词回看',
              onPressed: _showForgotWord,
              icon: const Icon(Icons.visibility_outlined),
            ),
            const SoundToggleButton(),
            const SizedBox(width: 4),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 2, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        PillTag(label: '第 $_roundNo 轮投票', color: AppColors.primary, icon: Icons.how_to_vote_rounded),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '存活 ${alive.length} 人 · 已出局 $deadCount 人',
                            textAlign: TextAlign.right,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.5, color: AppColors.textDim),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      '点击玩家卡片加 1 票，右上角“−”可减票；得票最高者出局，平票则重投。',
                      style: TextStyle(fontSize: 12, color: AppColors.textFaint, height: 1.4),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: GridView.builder(
                        padding: const EdgeInsets.only(bottom: 6),
                        physics: const BouncingScrollPhysics(),
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          mainAxisExtent: 112,
                        ),
                        itemCount: alive.length,
                        itemBuilder: (context, index) {
                          final player = alive[index];
                          return FadeSlideIn(
                            key: ValueKey('vote-tile-${player.id}'),
                            index: index,
                            child: _VoteTile(
                              player: player,
                              votes: _votes[player.id] ?? 0,
                              onAdd: () => _addVote(player.id),
                              onRemove: () => _removeVote(player.id),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        GhostButton(
                          label: '清空',
                          icon: Icons.clear_all_rounded,
                          height: 56,
                          onPressed: hasVotes && !_settling ? _clearVotes : null,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: GradientButton(
                            label: '结算本轮投票',
                            icon: Icons.how_to_vote_rounded,
                            loading: _settling,
                            onPressed: hasVotes && !_settling ? _settleVotes : null,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _VoteTile extends StatelessWidget {
  final Player player;
  final int votes;
  final VoidCallback onAdd;
  final VoidCallback onRemove;

  const _VoteTile({
    required this.player,
    required this.votes,
    required this.onAdd,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final active = votes > 0;
    final initial = player.name.isEmpty ? '?' : player.name.substring(0, 1);

    return ScaleTap(
      pressedScale: 0.95,
      onTap: onAdd,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.fromLTRB(12, 12, 10, 10),
        decoration: BoxDecoration(
          gradient: active
              ? const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0x3DFFC857), Color(0x14FF8A3D)],
                )
              : AppGradients.glass,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: active ? AppColors.primary.withValues(alpha: 0.7) : AppColors.border,
            width: active ? 1.4 : 1,
          ),
          boxShadow: active
              ? [
                  BoxShadow(
                    color: AppColors.primary.withValues(alpha: 0.18),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ]
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.secondary.withValues(alpha: active ? 0.22 : 0.12),
                    border: Border.all(color: AppColors.secondary.withValues(alpha: 0.35)),
                  ),
                  child: Text(
                    initial,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: AppColors.secondary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    player.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const Spacer(),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  transitionBuilder: (child, animation) => ScaleTransition(
                    scale: Tween<double>(begin: 0.6, end: 1).animate(animation),
                    child: FadeTransition(opacity: animation, child: child),
                  ),
                  child: Text(
                    '$votes',
                    key: ValueKey<int>(votes),
                    style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                      height: 1.0,
                      color: active ? AppColors.primary : AppColors.textFaint,
                    ),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.only(left: 3, bottom: 3),
                  child: Text('票', style: TextStyle(fontSize: 11.5, color: AppColors.textFaint)),
                ),
                const Spacer(),
                if (active)
                  Tooltip(
                    message: '减去一票',
                    child: ScaleTap(
                      onTap: onRemove,
                      pressedScale: 0.86,
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0x1AFFFFFF),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: const Icon(Icons.remove_rounded, size: 17, color: AppColors.textDim),
                      ),
                    ),
                  )
                else
                  const Padding(
                    padding: EdgeInsets.only(bottom: 4),
                    child: Icon(Icons.add_rounded, size: 18, color: AppColors.textFaint),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _NameAvatar extends StatelessWidget {
  final String name;

  const _NameAvatar({required this.name});

  @override
  Widget build(BuildContext context) {
    final initial = name.isEmpty ? '?' : name.substring(0, 1);
    return Container(
      width: 36,
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.secondary.withValues(alpha: 0.14),
        border: Border.all(color: AppColors.secondary.withValues(alpha: 0.35)),
      ),
      child: Text(
        initial,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.secondary),
      ),
    );
  }
}

/// 忘词回看：按住才显示词汇，松手即隐藏，防止旁人偷看。
class _HoldToRevealDialog extends StatefulWidget {
  final Player player;

  const _HoldToRevealDialog({required this.player});

  @override
  State<_HoldToRevealDialog> createState() => _HoldToRevealDialogState();
}

class _HoldToRevealDialogState extends State<_HoldToRevealDialog> {
  bool _holding = false;

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    final isBlank = player.role == GameRole.blank;
    final accent = isBlank ? AppColors.violet : AppColors.primary;

    return AlertDialog(
      title: Text('${player.name} 的词汇'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: double.maxFinite,
            height: 148,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: _holding ? accent.withValues(alpha: 0.12) : const Color(0x12FFFFFF),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: _holding ? accent.withValues(alpha: 0.6) : AppColors.border,
              ),
            ),
            child: _holding
                ? (isBlank
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '白板',
                            style: TextStyle(fontSize: 42, fontWeight: FontWeight.w900, color: accent),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            '没有词，请听别人描述后伪装',
                            style: TextStyle(fontSize: 12.5, color: AppColors.textDim),
                          ),
                        ],
                      )
                    : FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          player.word,
                          style: const TextStyle(fontSize: 46, fontWeight: FontWeight.w900, letterSpacing: 1.5),
                        ),
                      ))
                : const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.lock_outline_rounded, color: AppColors.textFaint, size: 34),
                      SizedBox(height: 10),
                      Text('词汇已隐藏', style: TextStyle(fontSize: 14, color: AppColors.textDim)),
                    ],
                  ),
          ),
          const SizedBox(height: 16),
          Listener(
            onPointerDown: (_) {
              setState(() => _holding = true);
              SoundService.play(SoundCue.tap, haptic: true);
            },
            onPointerUp: (_) => setState(() => _holding = false),
            onPointerCancel: (_) => setState(() => _holding = false),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              height: 54,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient: _holding ? null : AppGradients.primary,
                color: _holding ? accent.withValues(alpha: 0.25) : null,
                borderRadius: BorderRadius.circular(16),
                border: _holding ? Border.all(color: accent) : null,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.touch_app_rounded,
                    size: 20,
                    color: _holding ? accent : const Color(0xFF1A1205),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '按住显示 · 松手隐藏',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: _holding ? accent : const Color(0xFF1A1205),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            '只有按住时才显示，防止旁边的人偷看',
            style: TextStyle(fontSize: 11, color: AppColors.textFaint),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('我已记住'),
        ),
      ],
    );
  }
}

/// 发言计时器：30/60/90/120 秒可选，最后 5 秒滴答提醒。
class _SpeakerTimerSheet extends StatefulWidget {
  const _SpeakerTimerSheet();

  @override
  State<_SpeakerTimerSheet> createState() => _SpeakerTimerSheetState();
}

class _SpeakerTimerSheetState extends State<_SpeakerTimerSheet> {
  static const List<int> _presets = [30, 60, 90, 120];

  int _total = 60;
  int _remaining = 60;
  bool _running = false;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _start() {
    if (_running) return;
    if (_remaining <= 0) _remaining = _total;
    setState(() => _running = true);
    SoundService.play(SoundCue.tap, haptic: true);
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), _onTick);
  }

  void _pause() {
    _timer?.cancel();
    _timer = null;
    setState(() => _running = false);
    SoundService.play(SoundCue.tap, haptic: true);
  }

  void _reset({int? preset}) {
    _timer?.cancel();
    _timer = null;
    setState(() {
      if (preset != null) _total = preset;
      _remaining = _total;
      _running = false;
    });
    SoundService.play(SoundCue.tap, haptic: true);
  }

  void _onTick(Timer timer) {
    if (!mounted) {
      timer.cancel();
      return;
    }
    if (_remaining <= 1) {
      timer.cancel();
      _timer = null;
      setState(() {
        _remaining = 0;
        _running = false;
      });
      SoundService.heavyImpact();
      SoundService.play(SoundCue.confirm);
      return;
    }
    setState(() => _remaining -= 1);
    if (_remaining <= 5) {
      SoundService.play(SoundCue.tick);
    }
  }

  String get _timeText {
    final minutes = (_remaining ~/ 60).toString().padLeft(2, '0');
    final seconds = (_remaining % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final urgent = _remaining <= 5 && _remaining > 0;
    final accent = urgent ? AppColors.danger : AppColors.primary;
    final progress = _total == 0 ? 0.0 : _remaining / _total;
    final String primaryLabel;
    if (_running) {
      primaryLabel = '暂停';
    } else if (_remaining <= 0) {
      primaryLabel = '再来一次';
    } else if (_remaining == _total) {
      primaryLabel = '开始计时';
    } else {
      primaryLabel = '继续';
    }

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Row(
              children: [
                Icon(Icons.timer_outlined, size: 19, color: AppColors.primary),
                SizedBox(width: 8),
                Text('发言计时', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              ],
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: 184,
              height: 184,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox(
                    width: 184,
                    height: 184,
                    child: CircularProgressIndicator(
                      value: progress,
                      strokeWidth: 10,
                      strokeCap: StrokeCap.round,
                      backgroundColor: const Color(0x1AFFFFFF),
                      valueColor: AlwaysStoppedAnimation<Color>(accent),
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _timeText,
                        style: TextStyle(
                          fontSize: 42,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1,
                          color: urgent ? AppColors.danger : AppColors.text,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _running ? '发言中…' : (_remaining <= 0 ? '时间到！' : '剩余时间'),
                        style: const TextStyle(fontSize: 12, color: AppColors.textFaint),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final preset in _presets) ...[
                  ScaleTap(
                    onTap: () => _reset(preset: preset),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: _total == preset
                            ? AppColors.primary.withValues(alpha: 0.2)
                            : const Color(0x10FFFFFF),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: _total == preset
                              ? AppColors.primary.withValues(alpha: 0.6)
                              : AppColors.border,
                        ),
                      ),
                      child: Text(
                        '${preset}s',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: _total == preset ? AppColors.primary : AppColors.textDim,
                        ),
                      ),
                    ),
                  ),
                  if (preset != _presets.last) const SizedBox(width: 8),
                ],
              ],
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: GhostButton(
                    label: '重置',
                    icon: Icons.refresh_rounded,
                    expand: true,
                    height: 54,
                    onPressed: () => _reset(),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: GradientButton(
                    label: primaryLabel,
                    icon: _running ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    height: 54,
                    onPressed: _running ? _pause : _start,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
