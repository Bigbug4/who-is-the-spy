import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uncover_agent/models/game_models.dart';
import 'package:uncover_agent/screens/host_screen.dart';
import 'package:uncover_agent/screens/sound_settings_screen.dart';
import 'package:uncover_agent/screens/word_bank_manage_screen.dart';
import 'package:uncover_agent/services/game_service.dart';
import 'package:uncover_agent/services/issue_report_service.dart';
import 'package:uncover_agent/services/sound_service.dart';
import 'package:uncover_agent/services/update_service.dart';
import 'package:uncover_agent/services/word_pool_service.dart';
import 'package:uncover_agent/theme/app_theme.dart';
import 'package:uncover_agent/utils/app_logger.dart';
import 'package:uncover_agent/utils/page_transitions.dart';
import 'package:uncover_agent/widgets/common/app_background.dart';
import 'package:uncover_agent/widgets/common/glass_card.dart';
import 'package:uncover_agent/widgets/common/gradient_button.dart';

class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, this.releasePageUriOverride});

  final Uri? releasePageUriOverride;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  static const int _minPlayerCount = 3;
  static const int _maxPlayerCount = 12;
  static const int _minUndercover = 1;
  static const List<String> _issueTypeOptions = ['崩溃', '卡顿', '显示异常', '其他'];

  // 本地偏好键
  static const String _kNamesKey = 'setup_player_names';
  static const String _kRevealKey = 'setup_reveal_role';
  static const String _kRandomKey = 'setup_randomize_order';
  static const String _kBlankKey = 'setup_blank_enabled';
  static const String _kBankKey = 'setup_selected_bank';

  int playerNum = 4;
  int undercoverNum = 1;
  bool _blankEnabled = false;
  bool _randomizeOrder = true;
  bool _revealRoleOnElimination = true;
  List<String> _playerNames = const [];

  bool _isStarting = false;
  bool _isCheckingWordPool = true;
  bool _isSendingIssueReport = false;
  bool _isCheckingUpdate = false;
  String? _wordPoolError;
  List<WordBank> _wordBanks = [];
  String? _selectedWordBankId;
  String? _appVersion;
  String? _appBuildNumber;

  int get _blankCount => _blankEnabled ? 1 : 0;

  int get _maxUndercover => GameService.maxUndercover(playerNum, blankCount: _blankCount);

  int get _minPlayers => GameService.minPlayers(undercoverNum, blankCount: _blankCount);

  @override
  void initState() {
    super.initState();
    AppLogger.info('Setup screen initialized', name: 'SetupScreen');
    _init();
    _loadAppVersion();
  }

  /// 读取版本号用于首页页脚展示（读不到时只显示应用名，不影响使用）。
  Future<void> _loadAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() {
        _appVersion = info.version;
        _appBuildNumber = info.buildNumber;
      });
    } catch (_) {
      // 测试环境或平台通道不可用时忽略。
    }
  }

  Future<void> _openSoundSettings() async {
    SoundService.play(SoundCue.tap, haptic: true);
    await Navigator.push<void>(context, appRoute(const SoundSettingsScreen()));
  }

  Future<void> _init() async {
    await _restorePrefs();
    if (!mounted) return;
    await _loadWordBanks();
  }

  Future<void> _restorePrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedNames = prefs.getStringList(_kNamesKey);
      final savedReveal = prefs.getBool(_kRevealKey);
      final savedRandom = prefs.getBool(_kRandomKey);
      final savedBlank = prefs.getBool(_kBlankKey);
      final savedBankId = prefs.getString(_kBankKey);
      if (!mounted) return;
      setState(() {
        if (savedNames != null && savedNames.length <= _maxPlayerCount) {
          _playerNames = savedNames;
        }
        if (savedReveal != null) _revealRoleOnElimination = savedReveal;
        if (savedRandom != null) _randomizeOrder = savedRandom;
        if (savedBlank == true && playerNum >= 5) _blankEnabled = true;
        if (savedBankId != null && savedBankId.isNotEmpty) _selectedWordBankId = savedBankId;
        _normalizeCounts();
      });
    } catch (_) {
      // 偏好读取失败不影响使用默认值
    }
  }

  Future<void> _persistPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_kNamesKey, _playerNames);
      await prefs.setBool(_kRevealKey, _revealRoleOnElimination);
      await prefs.setBool(_kRandomKey, _randomizeOrder);
      await prefs.setBool(_kBlankKey, _blankEnabled);
      final bankId = _selectedWordBankId;
      if (bankId != null) await prefs.setString(_kBankKey, bankId);
    } catch (_) {
      // 忽略持久化失败
    }
  }

  /// 把卧底数、白板开关修正到当前玩家数允许的范围内。
  void _normalizeCounts() {
    if (_blankEnabled && GameService.maxUndercover(playerNum, blankCount: 1) < _minUndercover) {
      _blankEnabled = false;
    }
    final maxU = GameService.maxUndercover(playerNum, blankCount: _blankCount);
    if (undercoverNum > maxU) undercoverNum = maxU;
    if (undercoverNum < _minUndercover) undercoverNum = _minUndercover;
  }

  Future<void> _loadWordBanks() async {
    if (mounted) {
      setState(() {
        _isCheckingWordPool = true;
        _wordPoolError = null;
      });
    }

    try {
      final selectionState = await WordPoolService.getSelectionState(
        selectedBankId: _selectedWordBankId,
      );

      if (!mounted) return;
      setState(() {
        _isCheckingWordPool = false;
        _wordBanks = selectionState.banks;
        _selectedWordBankId = selectionState.selectedBankId;
      });
      AppLogger.info(
        'Word banks loaded (total=${selectionState.banks.length}, enabled=${selectionState.enabledBanks.length})',
        name: 'SetupScreen',
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isCheckingWordPool = false;
        _wordPoolError = error is StateError
            ? error.message
            : '词库加载失败，请检查 assets/wordbanks/index.json';
      });
      AppLogger.error('Word bank load failed', name: 'SetupScreen', error: error);
    }
  }

  List<WordBank> _enabledBanks() => _wordBanks.where((bank) => bank.enabled).toList();

  String _displayName(int index) {
    if (index < _playerNames.length && _playerNames[index].trim().isNotEmpty) {
      return _playerNames[index].trim();
    }
    return '玩家${index + 1}';
  }

  List<String> _buildSetupNames() {
    return List<String>.generate(playerNum, (index) {
      final raw = index < _playerNames.length ? _playerNames[index].trim() : '';
      return raw.isEmpty ? '玩家${index + 1}' : raw;
    });
  }

  Future<void> _startGame() async {
    final enabledBanks = _enabledBanks();
    final selectedId = _selectedWordBankId;
    if (selectedId == null || enabledBanks.isEmpty) {
      _showSnack('请先选择可用词库');
      return;
    }
    final selectedBank = _wordBanks.where((bank) => bank.id == selectedId).firstOrNull ?? enabledBanks.first;

    final setup = GameSetup(
      playerCount: playerNum,
      undercoverCount: undercoverNum,
      blankCount: _blankCount,
      wordBankId: selectedBank.id,
      wordBankName: selectedBank.name,
      revealRoleOnElimination: _revealRoleOnElimination,
      randomizeOrder: _randomizeOrder,
      playerNames: _buildSetupNames(),
    );

    AppLogger.info(
      'Start game tapped (players=${setup.playerCount}, undercover=${setup.undercoverCount}, blank=${setup.blankCount}, wordBank=${setup.wordBankId}, randomize=${setup.randomizeOrder})',
      name: 'SetupScreen',
    );
    await _persistPrefs();
    if (!mounted) return;

    setState(() => _isStarting = true);
    await Navigator.push(context, appRoute(HostScreen(setup: setup)));
    if (!mounted) return;
    setState(() => _isStarting = false);
    // 从游戏返回后刷新词库（可能刚导入过新词库）
    await _loadWordBanks();
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _bumpPlayer(int delta) {
    final next = (playerNum + delta).clamp(_minPlayerCount, _maxPlayerCount);
    if (next == playerNum) return;
    setState(() {
      playerNum = next;
      _normalizeCounts();
    });
    SoundService.play(SoundCue.tap, haptic: true);
    _persistPrefs();
  }

  void _bumpUndercover(int delta) {
    final next = (undercoverNum + delta).clamp(_minUndercover, _maxUndercover);
    if (next == undercoverNum) return;
    setState(() => undercoverNum = next);
    SoundService.play(SoundCue.tap, haptic: true);
    _persistPrefs();
  }

  void _setBlankEnabled(bool value) {
    setState(() {
      if (value) {
        if (playerNum < 5) playerNum = 5;
        final maxU = GameService.maxUndercover(playerNum, blankCount: 1);
        if (undercoverNum > maxU) undercoverNum = maxU;
        if (undercoverNum < _minUndercover) undercoverNum = _minUndercover;
        _blankEnabled = true;
      } else {
        _blankEnabled = false;
      }
      _normalizeCounts();
    });
    SoundService.play(SoundCue.tap, haptic: true);
    _persistPrefs();
  }

  Future<void> _editPlayerNames() async {
    final result = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _PlayerNamesSheet(
        playerCount: playerNum,
        initialNames: List<String>.generate(
          playerNum,
          (index) => index < _playerNames.length ? _playerNames[index] : '',
        ),
      ),
    );
    if (result == null) return;

    final normalized = List<String>.generate(_maxPlayerCount, (index) {
      if (index >= result.length) return '';
      final raw = result[index].trim();
      // 与默认昵称相同的输入不占用存储，便于后续随玩家人数自动重命名
      return raw == '玩家${index + 1}' ? '' : raw;
    });

    setState(() => _playerNames = normalized);
    SoundService.play(SoundCue.confirm);
    _persistPrefs();
  }

  Future<void> _openWordBankManageScreen() async {
    await Navigator.push<void>(context, appRoute(const WordBankManageScreen()));
    if (!mounted) return;
    await _loadWordBanks();
  }

  Future<void> _sendIssueReport() async {
    if (_isSendingIssueReport) return;

    final descriptionController = TextEditingController();
    var selectedIssueType = _issueTypeOptions.last;

    final reportInput = await showDialog<_IssueReportInput>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('发送问题日志'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('将打开邮箱并自动填入最近日志，你可以确认后发送。'),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    initialValue: selectedIssueType,
                    decoration: const InputDecoration(labelText: '问题类型'),
                    items: _issueTypeOptions
                        .map((type) => DropdownMenuItem<String>(value: type, child: Text(type)))
                        .toList(),
                    onChanged: (value) {
                      if (value == null) return;
                      setDialogState(() => selectedIssueType = value);
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: descriptionController,
                    maxLines: 4,
                    minLines: 3,
                    textInputAction: TextInputAction.newline,
                    decoration: const InputDecoration(
                      hintText: '可选：请描述问题发生时你做了什么',
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('取消'),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(
                    _IssueReportInput(
                      issueType: selectedIssueType,
                      description: descriptionController.text.trim(),
                    ),
                  ),
                  child: const Text('继续'),
                ),
              ],
            );
          },
        );
      },
    );

    descriptionController.dispose();
    if (reportInput == null || !mounted) return;

    setState(() => _isSendingIssueReport = true);
    AppLogger.info(
      'User triggered issue report email (type=${reportInput.issueType})',
      name: 'SetupScreen',
    );
    final success = await IssueReportService.sendLogsByEmail(
      userDescription: reportInput.description,
      issueType: reportInput.issueType,
    );

    if (!mounted) return;
    setState(() => _isSendingIssueReport = false);
    _showSnack(
      success
          ? '已打开邮箱，请确认后发送。'
          : IssueReportService.isConfigured
              ? '未找到可用邮箱客户端，请稍后重试。'
              : '未配置反馈邮箱，请通过应用商店页面反馈。',
    );
  }

  Future<void> _openReleasePage() async {
    if (_isCheckingUpdate) return;

    setState(() => _isCheckingUpdate = true);
    try {
      final launched = await UpdateService.openReleasePage(
        releasePageUriOverride: widget.releasePageUriOverride,
      );
      if (!mounted) return;

      if (!launched) {
        final isConfigured = widget.releasePageUriOverride != null || UpdateService.isConfigured;
        _showSnack(isConfigured ? '无法打开发布页，请稍后重试。' : '未配置发布页链接。');
      }
    } catch (error, stackTrace) {
      AppLogger.error(
        'Open release page failed',
        name: 'SetupScreen',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      _showSnack('无法打开发布页，请稍后重试。');
    } finally {
      if (mounted) setState(() => _isCheckingUpdate = false);
    }
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final canStart = !_isStarting && !_isCheckingWordPool && _wordPoolError == null && _wordBanks.isNotEmpty;

    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          titleSpacing: 20,
          title: Row(
            children: [
              const _LogoMark(),
              const SizedBox(width: 10),
              const Text('谁是卧底'),
            ],
          ),
          actions: [
            IconButton(
              onPressed: _isSendingIssueReport ? null : _sendIssueReport,
              tooltip: '反馈问题',
              icon: _isSendingIssueReport
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.bug_report_outlined),
            ),
            IconButton(
              onPressed: _isCheckingUpdate ? null : _openReleasePage,
              tooltip: '前往发布页',
              icon: _isCheckingUpdate
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.system_update_alt_outlined),
            ),
            const SizedBox(width: 6),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const _HeroSection(),
                          const SizedBox(height: 22),
                          _buildNumberCard(),
                          const SizedBox(height: 14),
                          _buildWordBankCard(),
                          const SizedBox(height: 14),
                          _buildPlayersCard(),
                          const SizedBox(height: 14),
                          _buildSoundCard(),
                          const SizedBox(height: 6),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        GradientButton(
                          label: _isStarting ? '正在准备…' : '开始游戏',
                          icon: Icons.play_arrow_rounded,
                          loading: _isStarting,
                          onPressed: canStart ? _startGame : null,
                        ),
                        const SizedBox(height: 8),
                        _buildVersionFooter(),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNumberCard() {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _CountTile(
                  label: '玩家',
                  hint: '$_minPlayers–$_maxPlayerCount 人',
                  value: playerNum,
                  accent: AppColors.secondary,
                  onDecrease: playerNum > _minPlayerCount ? () => _bumpPlayer(-1) : null,
                  onIncrease: playerNum < _maxPlayerCount ? () => _bumpPlayer(1) : null,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _CountTile(
                  label: '卧底',
                  hint: '$_minUndercover–$_maxUndercover 人',
                  value: undercoverNum,
                  accent: AppColors.danger,
                  onDecrease: undercoverNum > _minUndercover ? () => _bumpUndercover(-1) : null,
                  onIncrease: undercoverNum < _maxUndercover ? () => _bumpUndercover(1) : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _ToggleRow(
            icon: Icons.auto_awesome_outlined,
            title: '白板卧底',
            subtitle: '加入 1 名没有词的玩家，全靠演技蒙混过关',
            value: _blankEnabled,
            activeColor: AppColors.violet,
            onChanged: _setBlankEnabled,
          ),
          _ToggleRow(
            icon: Icons.shuffle_rounded,
            title: '随机看词顺序',
            subtitle: '打乱传手机的顺序，避免靠站位猜身份',
            value: _randomizeOrder,
            activeColor: AppColors.secondary,
            onChanged: (value) {
              setState(() => _randomizeOrder = value);
              SoundService.play(SoundCue.tap, haptic: true);
              _persistPrefs();
            },
          ),
          _ToggleRow(
            icon: Icons.visibility_outlined,
            title: '出局后公布身份',
            subtitle: '关闭后只提示已淘汰，不揭晓是平民还是卧底',
            value: _revealRoleOnElimination,
            activeColor: AppColors.primary,
            onChanged: (value) {
              setState(() => _revealRoleOnElimination = value);
              SoundService.play(SoundCue.tap, haptic: true);
              _persistPrefs();
            },
          ),
        ],
      ),
    );
  }

  Widget _buildWordBankCard() {
    final enabledBanks = _enabledBanks();
    final totalPairs = enabledBanks.fold<int>(0, (sum, bank) => sum + bank.entries.length);
    final selectedExists = _selectedWordBankId != null &&
        enabledBanks.any((bank) => bank.id == _selectedWordBankId);
    final selected = selectedExists
        ? _selectedWordBankId
        : (enabledBanks.isNotEmpty ? enabledBanks.first.id : null);

    Widget body;
    if (_isCheckingWordPool) {
      body = const Padding(
        padding: EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
            SizedBox(width: 10),
            Text('正在加载词库…'),
          ],
        ),
      );
    } else if (_wordPoolError != null) {
      body = Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_wordPoolError!, style: const TextStyle(color: AppColors.danger)),
            const SizedBox(height: 6),
            TextButton.icon(
              onPressed: _loadWordBanks,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('重试加载词库'),
            ),
          ],
        ),
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: const Color(0x12FFFFFF),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: selected,
                isExpanded: true,
                dropdownColor: AppColors.surfaceHigh,
                borderRadius: BorderRadius.circular(16),
                icon: const Icon(Icons.expand_more_rounded, color: AppColors.textDim),
                style: const TextStyle(color: AppColors.text, fontSize: 15, fontWeight: FontWeight.w600),
                items: enabledBanks
                    .map(
                      (bank) => DropdownMenuItem<String>(
                        value: bank.id,
                        child: Text(
                          '${bank.name}  ·  ${bank.entries.length} 组',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: enabledBanks.isEmpty
                    ? null
                    : (value) {
                        if (value == null) return;
                        setState(() => _selectedWordBankId = value);
                        SoundService.play(SoundCue.tap, haptic: true);
                        _persistPrefs();
                      },
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const Icon(Icons.layers_outlined, size: 15, color: AppColors.textFaint),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  enabledBanks.isEmpty
                      ? '当前未启用任何词库，请到词库管理中启用'
                      : '已启用 ${enabledBanks.length} 个词库 · 共 $totalPairs 组词对',
                  style: const TextStyle(fontSize: 12, color: AppColors.textFaint),
                ),
              ),
            ],
          ),
        ],
      );
    }

    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.menu_book_rounded, size: 19, color: AppColors.primary),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text('词库', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ),
              TextButton.icon(
                onPressed: _openWordBankManageScreen,
                icon: const Icon(Icons.tune_rounded, size: 17),
                label: const Text('管理词库'),
              ),
            ],
          ),
          body,
        ],
      ),
    );
  }

  Widget _buildSoundCard() {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.graphic_eq_rounded, size: 19, color: AppColors.primary),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ValueListenableBuilder<bool>(
                  valueListenable: SoundService.enabledNotifier,
                  builder: (context, enabled, _) => ValueListenableBuilder<String>(
                    valueListenable: SoundService.packNotifier,
                    builder: (context, packId, _) {
                      final pack = SoundPacks.byId(packId);
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('搞笑音效', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 2),
                          Text(
                            enabled ? '${pack.emoji} ${pack.name} · 错杀平民有专属 BGM' : '已静音 · 点右侧开关恢复',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, color: AppColors.textFaint),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
              ValueListenableBuilder<bool>(
                valueListenable: SoundService.enabledNotifier,
                builder: (context, enabled, _) => Tooltip(
                  message: enabled ? '关闭音效' : '开启音效',
                  child: Switch(value: enabled, onChanged: _toggleSound),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${SoundPacks.all.length} 套风格音效包 · 支持自定义替换',
                  style: const TextStyle(fontSize: 12, color: AppColors.textFaint),
                ),
              ),
              TextButton.icon(
                onPressed: _openSoundSettings,
                icon: const Icon(Icons.tune_rounded, size: 17),
                label: const Text('音效设置'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _toggleSound(bool value) async {
    final next = await SoundService.setEnabled(value);
    if (!mounted) return;
    _showSnack(next ? '音效已开启' : '音效已关闭，游戏全程静音');
  }

  /// 首页常驻版本页脚：始终可见，不用滚动。
  Widget _buildVersionFooter() {
    final version = _appVersion;
    final build = _appBuildNumber;
    final text = version == null
        ? '谁是卧底助手'
        : '谁是卧底助手 · v$version${build != null && build.isNotEmpty ? '（Build $build）' : ''}';
    return Text(
      text,
      style: const TextStyle(fontSize: 11.5, color: AppColors.textFaint, letterSpacing: 0.2),
    );
  }

  Widget _buildPlayersCard() {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: AppColors.secondary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.groups_rounded, size: 19, color: AppColors.secondary),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text('玩家名单', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ),
              TextButton.icon(
                onPressed: _editPlayerNames,
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('编辑昵称'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: List<Widget>.generate(playerNum, (index) {
              final isCustom = index < _playerNames.length && _playerNames[index].trim().isNotEmpty;
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: isCustom
                      ? AppColors.secondary.withValues(alpha: 0.12)
                      : const Color(0x10FFFFFF),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isCustom
                        ? AppColors.secondary.withValues(alpha: 0.35)
                        : AppColors.border,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${index + 1}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: isCustom ? AppColors.secondary : AppColors.textFaint,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _displayName(index),
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              );
            }),
          ),
          const SizedBox(height: 12),
          Text(
            '本局身份：平民 ${playerNum - undercoverNum - _blankCount} 人 · 卧底 $undercoverNum 人'
            '${_blankEnabled ? ' · 白板 1 人' : ''}',
            style: const TextStyle(fontSize: 12, color: AppColors.textFaint),
          ),
        ],
      ),
    );
  }
}

class _LogoMark extends StatelessWidget {
  const _LogoMark();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        gradient: AppGradients.primary,
        borderRadius: BorderRadius.circular(11),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.35),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: const Icon(Icons.theater_comedy_rounded, size: 20, color: Color(0xFF1A1205)),
    );
  }
}

class _HeroSection extends StatelessWidget {
  const _HeroSection();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const PillTag(label: 'PARTY GAME · 线下聚会', color: AppColors.secondary, icon: Icons.auto_awesome),
        const SizedBox(height: 16),
        Text('今晚，谁在说谎？', style: theme.textTheme.displayLarge),
        const SizedBox(height: 10),
        Text(
          '传一圈手机，看清自己的词，再用一句话描述找出混在人群里的卧底。',
          style: theme.textTheme.bodyMedium,
        ),
      ],
    );
  }
}

class _CountTile extends StatelessWidget {
  final String label;
  final String hint;
  final int value;
  final Color accent;
  final VoidCallback? onDecrease;
  final VoidCallback? onIncrease;

  const _CountTile({
    required this.label,
    required this.hint,
    required this.value,
    required this.accent,
    required this.onDecrease,
    required this.onIncrease,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: accent.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: accent),
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              _RoundIconButton(
                icon: Icons.remove_rounded,
                onPressed: onDecrease,
                color: accent,
                tooltip: '减少$label',
              ),
              Expanded(
                child: Center(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    transitionBuilder: (child, animation) => ScaleTransition(
                      scale: Tween<double>(begin: 0.7, end: 1).animate(animation),
                      child: FadeTransition(opacity: animation, child: child),
                    ),
                    child: Text(
                      '$value',
                      key: ValueKey<int>(value),
                      style: const TextStyle(
                        fontSize: 38,
                        fontWeight: FontWeight.w800,
                        height: 1.1,
                        letterSpacing: -1,
                      ),
                    ),
                  ),
                ),
              ),
              _RoundIconButton(
                icon: Icons.add_rounded,
                onPressed: onIncrease,
                color: accent,
                tooltip: '增加$label',
              ),
            ],
          ),
          const SizedBox(height: 4),
          Center(
            child: Text(
              hint,
              style: const TextStyle(fontSize: 11, color: AppColors.textFaint),
            ),
          ),
        ],
      ),
    );
  }
}

class _RoundIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final Color color;
  final String tooltip;

  const _RoundIconButton({
    required this.icon,
    required this.onPressed,
    required this.color,
    required this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Tooltip(
      message: tooltip,
      child: ScaleTap(
        onTap: onPressed,
        pressedScale: 0.88,
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: enabled ? color.withValues(alpha: 0.18) : const Color(0x0AFFFFFF),
            shape: BoxShape.circle,
            border: Border.all(
              color: enabled ? color.withValues(alpha: 0.35) : AppColors.border,
            ),
          ),
          child: Icon(
            icon,
            size: 19,
            color: enabled ? color : AppColors.textFaint.withValues(alpha: 0.5),
          ),
        ),
      ),
    );
  }
}

class _ToggleRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final Color activeColor;
  final ValueChanged<bool> onChanged;

  const _ToggleRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.activeColor,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: (value ? activeColor : AppColors.textFaint).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: value ? activeColor : AppColors.textFaint),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(subtitle, style: const TextStyle(fontSize: 11.5, color: AppColors.textFaint)),
              ],
            ),
          ),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _PlayerNamesSheet extends StatefulWidget {
  final int playerCount;
  final List<String> initialNames;

  const _PlayerNamesSheet({
    required this.playerCount,
    required this.initialNames,
  });

  @override
  State<_PlayerNamesSheet> createState() => _PlayerNamesSheetState();
}

class _PlayerNamesSheetState extends State<_PlayerNamesSheet> {
  late final List<TextEditingController> _controllers;

  @override
  void initState() {
    super.initState();
    _controllers = List<TextEditingController>.generate(
      widget.playerCount,
      (index) => TextEditingController(
        text: index < widget.initialNames.length ? widget.initialNames[index] : '',
      ),
    );
  }

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _resetNames() {
    for (final controller in _controllers) {
      controller.clear();
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.78;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 0),
              child: Row(
                children: [
                  const Expanded(
                    child: Text('编辑玩家昵称', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  ),
                  TextButton(onPressed: _resetNames, child: const Text('恢复默认')),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '留空则使用默认昵称“玩家N”，最多 8 个字',
                  style: TextStyle(fontSize: 12, color: AppColors.textFaint),
                ),
              ),
            ),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: widget.playerCount,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  return Row(
                    children: [
                      Container(
                        width: 30,
                        height: 30,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: AppColors.secondary.withValues(alpha: 0.14),
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '${index + 1}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: AppColors.secondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _controllers[index],
                          maxLength: 8,
                          textInputAction: index == widget.playerCount - 1
                              ? TextInputAction.done
                              : TextInputAction.next,
                          decoration: InputDecoration(
                            hintText: '玩家${index + 1}',
                            counterText: '',
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
                child: GradientButton(
                  label: '保存名单',
                  icon: Icons.check_rounded,
                  onPressed: () {
                    FocusScope.of(context).unfocus();
                    Navigator.of(context).pop(
                      _controllers.map((controller) => controller.text.trim()).toList(),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IssueReportInput {
  final String issueType;
  final String description;

  const _IssueReportInput({
    required this.issueType,
    required this.description,
  });
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
