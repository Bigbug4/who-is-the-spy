import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/sound_service.dart';
import '../services/word_pool_service.dart';
import '../theme/app_theme.dart';
import '../utils/page_transitions.dart';
import '../widgets/common/app_background.dart';
import '../widgets/common/glass_card.dart';
import '../widgets/common/gradient_button.dart';
import 'smart_import_screen.dart';
import 'word_bank_edit_screen.dart';

class WordBankManageScreen extends StatefulWidget {
  const WordBankManageScreen({super.key});

  @override
  State<WordBankManageScreen> createState() => _WordBankManageScreenState();
}

class _WordBankManageScreenState extends State<WordBankManageScreen> {
  bool _isLoading = true;
  List<WordBank> _banks = [];

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    if (mounted) {
      setState(() => _isLoading = true);
    }
    try {
      final banks = await WordPoolService.loadBanks();
      if (!mounted) return;
      setState(() {
        _banks = banks;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showSnack(error is StateError ? error.message : '词库加载失败：$error');
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Color _accentOf(WordBank bank) {
    if (bank.isUser) return AppColors.secondary;
    const palette = [
      AppColors.primary,
      AppColors.success,
      AppColors.violet,
      AppColors.secondary,
      AppColors.danger,
    ];
    final index = bank.id.hashCode.abs() % palette.length;
    return palette[index];
  }

  Future<void> _toggleBank(WordBank bank, bool enabled) async {
    try {
      await WordPoolService.setBankEnabled(bank.id, enabled);
      SoundService.play(SoundCue.tap, haptic: true);
      await _reload();
    } catch (error) {
      _showSnack(error is StateError ? error.message : error.toString());
    }
  }

  Future<void> _openSmartImport() async {
    final imported = await Navigator.push<WordBank>(
      context,
      appRoute(const SmartImportScreen()),
    );
    if (imported == null || !mounted) return;
    await _reload();
    _showSnack('已导入「${imported.name}」，共 ${imported.entries.length} 组词对');
  }

  Future<void> _createUserBank() async {
    final nameController = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('新建空白词库'),
        content: TextField(
          controller: nameController,
          maxLength: 20,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: '词库名称',
            hintText: '例如：露营专场',
            counterText: '',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, nameController.text.trim()),
            child: const Text('创建'),
          ),
        ],
      ),
    );
    nameController.dispose();

    if (name == null || name.isEmpty) return;
    if (!mounted) return;

    final bank = WordPoolService.createEmptyUserBank(name);
    final edited = await Navigator.push<WordBank>(
      context,
      appRoute(WordBankEditScreen(bank: bank)),
    );

    if (edited == null) return;
    await WordPoolService.saveUserBank(edited);
    await _reload();
    _showSnack('词库「${edited.name}」已创建');
  }

  Future<void> _exportBank(WordBank bank) async {
    try {
      final toml = await WordPoolService.exportBankToToml(bank.id);
      if (!mounted) return;

      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('导出：${bank.name}'),
          content: SizedBox(
            width: double.maxFinite,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: SingleChildScrollView(
                child: SelectableText(
                  toml,
                  style: const TextStyle(fontSize: 12.5, height: 1.5, fontFamily: 'monospace'),
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: toml));
                if (!dialogContext.mounted) return;
                Navigator.pop(dialogContext);
                _showSnack('TOML 已复制到剪贴板');
              },
              child: const Text('复制 TOML'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('关闭'),
            ),
          ],
        ),
      );
    } catch (error) {
      _showSnack(error is StateError ? error.message : error.toString());
    }
  }

  Future<void> _editBank(WordBank bank) async {
    final edited = await Navigator.push<WordBank>(
      context,
      appRoute(WordBankEditScreen(bank: bank)),
    );
    if (edited == null) return;
    await WordPoolService.saveUserBank(edited);
    await _reload();
  }

  Future<void> _deleteBank(WordBank bank) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除词库'),
        content: Text('确定删除词库“${bank.name}”吗？删除后无法恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            child: const Text('删除'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    try {
      await WordPoolService.deleteUserBank(bank.id);
      await _reload();
      _showSnack('已删除「${bank.name}」');
    } catch (error) {
      _showSnack(error is StateError ? error.message : error.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final defaultBanks = _banks.where((b) => b.isDefault).toList();
    final userBanks = _banks.where((b) => b.isUser).toList();
    final totalPairs = _banks.fold<int>(0, (sum, b) => sum + b.entries.length);

    return AppBackground(
      glowA: AppColors.primary,
      glowB: AppColors.secondary,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('词库管理'),
          actions: [
            IconButton(
              tooltip: '新建词库',
              onPressed: _createUserBank,
              icon: const Icon(Icons.add_rounded),
            ),
            const SizedBox(width: 4),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
                      children: [
                        _buildIntroCard(userBanks.length, totalPairs),
                        const SizedBox(height: 18),
                        _buildSectionTitle('我的词库', '${userBanks.length} 个'),
                        const SizedBox(height: 10),
                        if (userBanks.isEmpty)
                          _buildEmptyUserHint()
                        else
                          for (var i = 0; i < userBanks.length; i++) ...[
                            _buildBankCard(userBanks[i], index: i),
                            const SizedBox(height: 10),
                          ],
                        const SizedBox(height: 12),
                        _buildSectionTitle('官方词库', '${defaultBanks.length} 个'),
                        const SizedBox(height: 10),
                        for (var i = 0; i < defaultBanks.length; i++) ...[
                          _buildBankCard(defaultBanks[i], index: i),
                          const SizedBox(height: 10),
                        ],
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildIntroCard(int userCount, int totalPairs) {
    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  gradient: AppGradients.primary,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Icon(Icons.auto_awesome_rounded, size: 22, color: Color(0xFF1A1205)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('用自己的词库开一局', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 3),
                    Text(
                      '已有 ${_banks.length} 个词库 · $totalPairs 组词对',
                      style: const TextStyle(fontSize: 12, color: AppColors.textDim),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            '让豆包、元宝等 AI 生成词库，整段粘贴进来就能自动识别成词对；也支持表格、JSON、TOML 等格式。',
            style: TextStyle(fontSize: 12.5, color: AppColors.textDim, height: 1.5),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: GradientButton(
                  label: '智能导入 / AI 出题',
                  icon: Icons.auto_awesome_rounded,
                  height: 50,
                  onPressed: _openSmartImport,
                ),
              ),
              const SizedBox(width: 10),
              GhostButton(
                label: '手动新建',
                icon: Icons.edit_note_rounded,
                height: 50,
                onPressed: _createUserBank,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyUserHint() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      decoration: BoxDecoration(
        color: const Color(0x0AFFFFFF),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
      ),
      child: const Row(
        children: [
          Icon(Icons.inbox_outlined, color: AppColors.textFaint),
          SizedBox(width: 12),
          Expanded(
            child: Text(
              '还没有自己的词库，点上方“智能导入”粘贴一段 AI 生成的词库试试。',
              style: TextStyle(fontSize: 12.5, color: AppColors.textDim, height: 1.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(String title, String trailing) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textDim)),
          const Spacer(),
          Text(trailing, style: const TextStyle(fontSize: 12, color: AppColors.textFaint)),
        ],
      ),
    );
  }

  Widget _buildBankCard(WordBank bank, {required int index}) {
    final accent = _accentOf(bank);
    final previewPairs = bank.entries.take(2).map((p) => '${p.civilian} · ${p.undercover}').join('   ');

    return FadeSlideIn(
      index: index,
      child: GlassCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
        radius: 22,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: accent.withValues(alpha: 0.3)),
                  ),
                  child: Icon(
                    bank.isUser ? Icons.favorite_rounded : Icons.menu_book_rounded,
                    size: 20,
                    color: accent,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              bank.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                            ),
                          ),
                          const SizedBox(width: 6),
                          PillTag(
                            label: bank.isUser ? '我的' : '官方',
                            color: bank.isUser ? AppColors.secondary : AppColors.textFaint,
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${bank.entries.length} 组词对 · ${bank.enabled ? '已启用' : '已停用'}',
                        style: const TextStyle(fontSize: 12, color: AppColors.textFaint),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: bank.enabled,
                  onChanged: (value) => _toggleBank(bank, value),
                ),
              ],
            ),
            if (previewPairs.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6, right: 6),
                child: Text(
                  '$previewPairs …',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5, color: AppColors.textDim),
                ),
              ),
            const SizedBox(height: 2),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () => _exportBank(bank),
                  icon: const Icon(Icons.ios_share_rounded, size: 15),
                  label: const Text('导出'),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.textDim,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 34),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
                if (bank.isUser)
                  TextButton.icon(
                    onPressed: () => _editBank(bank),
                    icon: const Icon(Icons.edit_outlined, size: 15),
                    label: const Text('编辑'),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.textDim,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 34),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                if (bank.isUser)
                  TextButton.icon(
                    onPressed: () => _deleteBank(bank),
                    icon: const Icon(Icons.delete_outline_rounded, size: 15),
                    label: const Text('删除'),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 34),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                const Spacer(),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
