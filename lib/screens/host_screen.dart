import 'dart:math' as math;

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
import 'vote_screen.dart';

class HostScreen extends StatefulWidget {
  final GameSetup setup;

  const HostScreen({super.key, required this.setup});

  @override
  State<HostScreen> createState() => _HostScreenState();
}

class _HostScreenState extends State<HostScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _flipController;
  GameRound? _round;
  bool _isLoading = true;
  String? _loadError;
  int _index = 0;
  bool _revealed = false;

  @override
  void initState() {
    super.initState();
    _flipController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 460),
    );
    _initRound();
  }

  @override
  void dispose() {
    _flipController.dispose();
    super.dispose();
  }

  Future<void> _initRound() async {
    try {
      final round = await GameService.createRound(widget.setup);
      if (!mounted) return;
      setState(() {
        _round = round;
        _index = 0;
        _revealed = false;
        _isLoading = false;
        _loadError = null;
      });
      _flipController.value = 0;
      SoundService.play(SoundCue.shuffle);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = error is StateError ? error.message : error.toString();
      });
    }
  }

  void _revealWord() {
    if (_revealed || _flipController.isAnimating) return;
    setState(() => _revealed = true);
    SoundService.play(SoundCue.flip, haptic: true);
    _flipController.forward();
  }

  Future<void> _goNext() async {
    final round = _round;
    if (round == null || !_revealed || _flipController.isAnimating) return;

    if (_index >= round.players.length - 1) {
      SoundService.play(SoundCue.confirm, haptic: true);
      await Navigator.pushReplacement<void, void>(
        context,
        appRoute(VoteScreen(round: round, setup: widget.setup)),
      );
      return;
    }

    SoundService.play(SoundCue.next, haptic: true);
    await _flipController.reverse();
    if (!mounted) return;
    setState(() {
      _index += 1;
      _revealed = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AppBackground(
      glowA: AppColors.primary,
      glowB: AppColors.violet,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('查看词汇'),
          leading: IconButton(
            tooltip: '返回设置',
            icon: const Icon(Icons.close_rounded),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          actions: const [
            SoundToggleButton(),
            SizedBox(width: 4),
          ],
        ),
        body: SafeArea(
          top: false,
          child: _buildBody(),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 18),
            Text('正在洗牌，准备身份…', style: TextStyle(color: AppColors.textDim)),
          ],
        ),
      );
    }

    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.sentiment_dissatisfied_rounded, size: 48, color: AppColors.textFaint),
              const SizedBox(height: 14),
              Text(_loadError!, textAlign: TextAlign.center),
              const SizedBox(height: 20),
              GradientButton(
                label: '重试',
                icon: Icons.refresh_rounded,
                expand: false,
                onPressed: () {
                  setState(() {
                    _isLoading = true;
                    _loadError = null;
                  });
                  _initRound();
                },
              ),
              const SizedBox(height: 10),
              GhostButton(
                label: '返回设置',
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ],
          ),
        ),
      );
    }

    final round = _round;
    if (round == null || round.players.isEmpty) {
      return const Center(child: Text('没有可用玩家数据'));
    }

    final player = round.players[_index];
    final total = round.players.length;
    final isLast = _index >= total - 1;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Column(
            children: [
              Row(
                children: [
                  Text(
                    '第 ${_index + 1} / $total 位',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textDim),
                  ),
                  const Spacer(),
                  const PillTag(label: '传阅模式 · 看完请收起', color: AppColors.textDim, icon: Icons.lock_outline_rounded),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: (_index + 1) / total),
                  duration: const Duration(milliseconds: 320),
                  curve: Curves.easeOutCubic,
                  builder: (context, value, _) => LinearProgressIndicator(
                    value: value,
                    minHeight: 6,
                    backgroundColor: const Color(0x1AFFFFFF),
                    valueColor: const AlwaysStoppedAnimation<Color>(AppColors.primary),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                '请把手机交给',
                style: TextStyle(fontSize: 13, color: AppColors.textFaint, letterSpacing: 1.5),
              ),
              const SizedBox(height: 4),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 0.25),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: Text(
                  player.name,
                  key: ValueKey('name-${player.id}'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final cardHeight = math.min(constraints.maxHeight, 400.0);
                    return Center(
                      child: SizedBox(
                        height: cardHeight,
                        width: double.infinity,
                        child: _FlipCard(
                          controller: _flipController,
                          player: player,
                          onTap: _revealWord,
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 18),
              if (!_revealed)
                GradientButton(
                  label: '点击查看我的词',
                  icon: Icons.visibility_rounded,
                  onPressed: _revealWord,
                )
              else
                GradientButton(
                  label: isLast ? '全员就绪，开始投票' : '我记住了，下一位',
                  icon: isLast ? Icons.how_to_vote_rounded : Icons.arrow_forward_rounded,
                  onPressed: _goNext,
                ),
              const SizedBox(height: 8),
              Text(
                _revealed ? '看完请点击上方按钮，把手机传给下一位' : '确认周围没人偷看，再翻开卡片',
                style: const TextStyle(fontSize: 12, color: AppColors.textFaint),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FlipCard extends StatelessWidget {
  final AnimationController controller;
  final Player player;
  final VoidCallback onTap;

  const _FlipCard({
    required this.controller,
    required this.player,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final angle = controller.value * math.pi;
        final showBack = angle > math.pi / 2;
        final matrix = Matrix4.identity()
          ..setEntry(3, 2, 0.0012)
          ..rotateY(angle);

        Widget face;
        if (showBack) {
          face = Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()..rotateY(math.pi),
            child: _CardBack(player: player),
          );
        } else {
          face = _CardFront(playerName: player.name, hintKey: ValueKey('front-${player.id}'));
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Transform(
            alignment: Alignment.center,
            transform: matrix,
            child: face,
          ),
        );
      },
    );
  }
}

class _CardFront extends StatelessWidget {
  final String playerName;
  final Key hintKey;

  const _CardFront({required this.playerName, required this.hintKey});

  @override
  Widget build(BuildContext context) {
    return Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(32),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF26325F), Color(0xFF141B36)],
          ),
          border: Border.all(color: AppColors.borderStrong, width: 1.2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 30,
              offset: const Offset(0, 16),
            ),
          ],
        ),
        child: Stack(
          children: [
            Positioned(
              top: -40,
              right: -40,
              child: Container(
                width: 180,
                height: 180,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0x14FFFFFF), width: 28),
                ),
              ),
            ),
            Positioned(
              bottom: -60,
              left: -50,
              child: Container(
                width: 200,
                height: 200,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0x10FFFFFF), width: 34),
                ),
              ),
            ),
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 96,
                    height: 96,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: AppGradients.primary,
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.35),
                          blurRadius: 28,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: const Icon(Icons.question_mark_rounded, size: 52, color: Color(0xFF1A1205)),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    playerName,
                    key: hintKey,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    '轻触卡片，查看只属于你的词',
                    style: TextStyle(fontSize: 13, color: AppColors.textDim),
                  ),
                ],
              ),
            ),
          ],
        ),
    );
  }
}

class _CardBack extends StatelessWidget {
  final Player player;

  const _CardBack({required this.player});

  @override
  Widget build(BuildContext context) {
    final isBlank = player.role == GameRole.blank;
    final accent = isBlank ? AppColors.violet : AppColors.primary;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(32),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isBlank
              ? const [Color(0xFF3A2A6E), Color(0xFF1B1638)]
              : const [Color(0xFF3B2F12), Color(0xFF1A1830)],
        ),
        border: Border.all(color: accent.withValues(alpha: 0.55), width: 1.4),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.22),
            blurRadius: 34,
            offset: const Offset(0, 16),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(isBlank ? Icons.style_rounded : Icons.lock_open_rounded, size: 15, color: accent),
                const SizedBox(width: 6),
                Text(
                  isBlank ? '你的身份' : '你的秘密词',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2,
                    color: accent,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              player.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14, color: AppColors.textDim),
            ),
            Expanded(
              child: Center(
                child: isBlank
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '白板',
                              style: TextStyle(
                                fontSize: 76,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 8,
                                color: accent,
                                shadows: [
                                  Shadow(color: accent.withValues(alpha: 0.5), blurRadius: 24),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 8),
                            child: Text(
                              '你没有词。\n听别人怎么描述，再巧妙地伪装成平民。',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 13, height: 1.5, color: AppColors.textDim),
                            ),
                          ),
                        ],
                      )
                    : FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Text(
                            player.word,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 68,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 2,
                              color: AppColors.text,
                              shadows: [
                                Shadow(color: accent.withValues(alpha: 0.55), blurRadius: 26),
                              ],
                            ),
                          ),
                        ),
                      ),
              ),
            ),
            const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.visibility_off_outlined, size: 13, color: AppColors.textFaint),
                SizedBox(width: 6),
                Text(
                  '别让其他人看到，看完点下方按钮收起',
                  style: TextStyle(fontSize: 11.5, color: AppColors.textFaint),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
