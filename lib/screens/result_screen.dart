import 'package:flutter/material.dart';

import '../models/game_models.dart';
import '../services/sound_service.dart';
import '../services/word_pool_service.dart';
import '../theme/app_theme.dart';
import '../utils/page_transitions.dart';
import '../widgets/common/app_background.dart';
import '../widgets/common/glass_card.dart';
import '../widgets/common/gradient_button.dart';
import '../widgets/common/sound_toggle_button.dart';
import 'host_screen.dart';

/// 结算页：展示胜负、本局词对、全员身份与得票记录，支持再来一局。
class ResultScreen extends StatefulWidget {
  final List<Player> players;
  final GameSetup setup;
  final WordPair wordPair;
  final String bankName;
  final List<VoteRoundRecord> history;
  final bool civiliansWin;

  const ResultScreen({
    super.key,
    required this.players,
    required this.setup,
    required this.wordPair,
    required this.bankName,
    required this.history,
    required this.civiliansWin,
  });

  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      SoundService.heavyImpact();
      // 结局名场面：平民胜利＝吵闹喜庆，卧底胜利＝鬼祟潜行接夸张揭晓
      SoundService.play(widget.civiliansWin ? SoundCue.winCivilian : SoundCue.winUndercover);
    });
  }

  String _nameOf(int playerId) {
    for (final player in widget.players) {
      if (player.id == playerId) return player.name;
    }
    return '玩家';
  }

  Future<void> _playAgain() async {
    await Navigator.of(context).pushAndRemoveUntil<void>(
      appRoute(HostScreen(setup: widget.setup)),
      (route) => route.isFirst,
    );
  }

  void _backHome() {
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final win = widget.civiliansWin;
    final sortedPlayers = List<Player>.of(widget.players)..sort((a, b) => a.id.compareTo(b.id));
    final gradient = win ? AppGradients.victoryCivilian : AppGradients.victoryUndercover;

    return AppBackground(
      glowA: win ? AppColors.success : AppColors.danger,
      glowB: win ? AppColors.secondary : AppColors.violet,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Stack(
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Column(
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildHero(win, gradient),
                              const SizedBox(height: 24),
                              _buildWordPairCard(),
                              const SizedBox(height: 14),
                              _buildPlayersCard(sortedPlayers),
                              if (widget.history.isNotEmpty) ...[
                                const SizedBox(height: 14),
                                _buildHistoryCard(),
                              ],
                            ],
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
                        child: Row(
                          children: [
                            Expanded(
                              child: GhostButton(
                                label: '返回首页',
                                icon: Icons.home_outlined,
                                expand: true,
                                height: 56,
                                onPressed: _backHome,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 2,
                              child: GradientButton(
                                label: '再来一局',
                                icon: Icons.replay_rounded,
                                gradient: gradient,
                                onPressed: _playAgain,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // 结局音效播到一半也能一键静音/跳过
              const Positioned(top: 4, right: 8, child: SoundToggleButton()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHero(bool win, Gradient gradient) {
    final title = win ? '平民胜利' : '卧底胜利';
    final subtitle = win ? '好人的眼睛是雪亮的，卧底无处可藏。' : '伪装大师骗过了所有人，演技封神。';
    final winLabel = win ? 'CIVILIANS WIN' : 'UNDERCOVER WIN';

    return Column(
      children: [
        const SizedBox(height: 8),
        TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0.4, end: 1),
          duration: const Duration(milliseconds: 700),
          curve: Curves.elasticOut,
          builder: (context, value, child) => Transform.scale(scale: value, child: child),
          child: Container(
            width: 104,
            height: 104,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: gradient,
              boxShadow: [
                BoxShadow(
                  color: (win ? AppColors.success : AppColors.danger).withValues(alpha: 0.45),
                  blurRadius: 36,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: Icon(
              win ? Icons.emoji_events_rounded : Icons.theater_comedy_rounded,
              size: 54,
              color: const Color(0xFF0B1020),
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          winLabel,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            letterSpacing: 4,
            color: (win ? AppColors.success : AppColors.danger),
          ),
        ),
        const SizedBox(height: 8),
        ShaderMask(
          shaderCallback: (bounds) => gradient.createShader(bounds),
          child: Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 44,
              fontWeight: FontWeight.w900,
              height: 1.1,
              letterSpacing: 1,
              color: Colors.white,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 14, color: AppColors.textDim, height: 1.5),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            PillTag(label: '${widget.setup.playerCount} 人局', color: AppColors.textDim, icon: Icons.groups_rounded),
            PillTag(label: '共 ${widget.history.length} 轮投票', color: AppColors.secondary, icon: Icons.how_to_vote_outlined),
            PillTag(label: widget.bankName, color: AppColors.primary, icon: Icons.menu_book_rounded),
            if (widget.setup.blankCount > 0)
              const PillTag(label: '含白板', color: AppColors.violet, icon: Icons.style_rounded),
          ],
        ),
      ],
    );
  }

  Widget _buildWordPairCard() {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.key_rounded, size: 16, color: AppColors.primary),
              SizedBox(width: 6),
              Text('本局词对', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: _WordBlock(label: '平民词', word: widget.wordPair.civilian, color: AppColors.success)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Icon(Icons.compare_arrows_rounded, color: AppColors.textFaint.withValues(alpha: 0.8)),
              ),
              Expanded(child: _WordBlock(label: '卧底词', word: widget.wordPair.undercover, color: AppColors.danger)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPlayersCard(List<Player> sortedPlayers) {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.badge_outlined, size: 16, color: AppColors.secondary),
              SizedBox(width: 6),
              Text('全员身份揭晓', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < sortedPlayers.length; i++)
            FadeSlideIn(
              index: i,
              child: _PlayerRow(player: sortedPlayers[i]),
            ),
        ],
      ),
    );
  }

  Widget _buildHistoryCard() {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.fact_check_outlined, size: 16, color: AppColors.violet),
              SizedBox(width: 6),
              Text('投票记录', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 8),
          for (final record in widget.history)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.violet.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '${record.round}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.violet),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          record.isTie
                              ? '平票重投，无人淘汰'
                              : '淘汰 ${_nameOf(record.eliminatedPlayerId ?? -1)}'
                                  '${record.eliminatedRole != null ? '（${record.eliminatedRole!.label}）' : ''}',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.35),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _formatVotes(record.votesByPlayerId),
                          style: const TextStyle(fontSize: 11.5, color: AppColors.textFaint, height: 1.4),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  String _formatVotes(Map<int, int> votes) {
    final entries = votes.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    if (entries.isEmpty) return '无有效票数';
    return entries.map((e) => '${_nameOf(e.key)} ${e.value} 票').join(' · ');
  }
}

class _WordBlock extends StatelessWidget {
  final String label;
  final String word;
  final Color color;

  const _WordBlock({required this.label, required this.word, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color)),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              word,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }
}

class _PlayerRow extends StatelessWidget {
  final Player player;

  const _PlayerRow({required this.player});

  @override
  Widget build(BuildContext context) {
    final roleColor = AppColors.roleColor(player.role);
    final initial = player.name.isEmpty ? '?' : player.name.characters.first;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: roleColor.withValues(alpha: 0.16),
              border: Border.all(color: roleColor.withValues(alpha: 0.4)),
            ),
            child: Text(
              initial,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: roleColor),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  player.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  player.role == GameRole.blank ? '没有词' : '词：${player.word}',
                  style: const TextStyle(fontSize: 12, color: AppColors.textFaint),
                ),
              ],
            ),
          ),
          PillTag(label: player.role.label, color: roleColor),
          const SizedBox(width: 6),
          Icon(
            player.isAlive ? Icons.favorite_rounded : Icons.heart_broken_rounded,
            size: 15,
            color: player.isAlive ? AppColors.success : AppColors.textFaint,
          ),
        ],
      ),
    );
  }
}
