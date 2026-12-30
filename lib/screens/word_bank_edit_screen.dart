import 'package:flutter/material.dart';

import '../services/sound_service.dart';
import '../services/word_pool_service.dart';
import '../theme/app_theme.dart';
import '../widgets/common/app_background.dart';
import '../widgets/common/glass_card.dart';
import '../widgets/common/gradient_button.dart';

class WordBankEditScreen extends StatefulWidget {
  final WordBank bank;

  const WordBankEditScreen({
    super.key,
    required this.bank,
  });

  @override
  State<WordBankEditScreen> createState() => _WordBankEditScreenState();
}

class _WordBankEditScreenState extends State<WordBankEditScreen> {
  late final TextEditingController _nameController;
  late List<WordPair> _entries;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.bank.name);
    _entries = [...widget.bank.entries];
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _addEntry() async {
    final civilianController = TextEditingController();
    final undercoverController = TextEditingController();

    final entry = await showDialog<WordPair>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('新增词条'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: civilianController,
              autofocus: true,
              maxLength: 12,
              decoration: const InputDecoration(
                labelText: '平民词',
                hintText: '例如：火锅',
                counterText: '',
                prefixIcon: Icon(Icons.person_outline_rounded, size: 19, color: AppColors.success),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: undercoverController,
              maxLength: 12,
              decoration: const InputDecoration(
                labelText: '卧底词',
                hintText: '例如：麻辣烫',
                counterText: '',
                prefixIcon: Icon(Icons.theater_comedy_outlined, size: 19, color: AppColors.danger),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () {
              final civilian = civilianController.text.trim();
              final undercover = undercoverController.text.trim();
              if (civilian.isEmpty || undercover.isEmpty) {
                ScaffoldMessenger.of(dialogContext).showSnackBar(
                  const SnackBar(content: Text('平民词和卧底词都不能为空')),
                );
                return;
              }
              if (civilian == undercover) {
                ScaffoldMessenger.of(dialogContext).showSnackBar(
                  const SnackBar(content: Text('平民词和卧底词不能相同')),
                );
                return;
              }
              Navigator.pop(
                dialogContext,
                WordPair(
                  civilian: civilian,
                  undercover: undercover,
                  category: widget.bank.name,
                  difficulty: 'custom',
                ),
              );
            },
            child: const Text('添加'),
          ),
        ],
      ),
    );

    civilianController.dispose();
    undercoverController.dispose();

    if (entry == null) return;

    setState(() {
      _entries = [..._entries, entry];
    });
    SoundService.play(SoundCue.tap, haptic: true);
  }

  void _removeEntry(int index) {
    setState(() {
      _entries.removeAt(index);
    });
    SoundService.play(SoundCue.tap);
  }

  void _save() {
    final normalizedName = _nameController.text.trim();
    if (normalizedName.isEmpty) {
      _showSnack('词库名称不能为空');
      return;
    }
    if (_entries.isEmpty) {
      _showSnack('请至少保留一个词条');
      return;
    }

    final updatedEntries = _entries
        .map(
          (item) => WordPair(
            civilian: item.civilian,
            undercover: item.undercover,
            category: normalizedName,
            difficulty: item.difficulty,
          ),
        )
        .toList();

    SoundService.play(SoundCue.confirm, haptic: true);
    Navigator.pop(
      context,
      widget.bank.copyWith(
        name: normalizedName,
        entries: updatedEntries,
      ),
    );
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return AppBackground(
      glowA: AppColors.secondary,
      glowB: AppColors.violet,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('编辑词库'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: TextButton(
                onPressed: _save,
                style: TextButton.styleFrom(
                  backgroundColor: AppColors.primary.withValues(alpha: 0.16),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                ),
                child: const Text('保存'),
              ),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _addEntry,
          backgroundColor: AppColors.primary,
          foregroundColor: const Color(0xFF1A1205),
          elevation: 0,
          icon: const Icon(Icons.add_rounded),
          label: const Text('添加词条', style: TextStyle(fontWeight: FontWeight.w700)),
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Column(
                  children: [
                    GlassCard(
                      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _nameController,
                              maxLength: 20,
                              decoration: const InputDecoration(
                                labelText: '词库名称',
                                counterText: '',
                                prefixIcon: Icon(Icons.drive_file_rename_outline_rounded, size: 19),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Row(
                        children: [
                          Text(
                            '词条列表',
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textDim),
                          ),
                          const Spacer(),
                          Text(
                            '共 ${_entries.length} 组',
                            style: const TextStyle(fontSize: 12, color: AppColors.textFaint),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: _entries.isEmpty
                          ? _buildEmptyState()
                          : ListView.separated(
                              padding: const EdgeInsets.only(bottom: 90),
                              itemCount: _entries.length,
                              separatorBuilder: (_, _) => const SizedBox(height: 8),
                              itemBuilder: (context, index) {
                                final entry = _entries[index];
                                return GlassCard(
                                  padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
                                  radius: 18,
                                  elevated: false,
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 26,
                                        height: 26,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: const Color(0x12FFFFFF),
                                          shape: BoxShape.circle,
                                        ),
                                        child: Text(
                                          '${index + 1}',
                                          style: const TextStyle(fontSize: 11, color: AppColors.textFaint),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                entry.civilian,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w600,
                                                  color: AppColors.success,
                                                ),
                                              ),
                                            ),
                                            const Padding(
                                              padding: EdgeInsets.symmetric(horizontal: 8),
                                              child: Icon(Icons.arrow_forward_rounded, size: 14, color: AppColors.textFaint),
                                            ),
                                            Flexible(
                                              child: Text(
                                                entry.undercover,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w600,
                                                  color: AppColors.danger,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: '删除词条',
                                        onPressed: () => _removeEntry(index),
                                        icon: const Icon(Icons.delete_outline_rounded, size: 20, color: AppColors.textFaint),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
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

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.playlist_add_rounded, size: 46, color: AppColors.textFaint),
          const SizedBox(height: 12),
          const Text('暂无词条', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          const Text(
            '点击右下角“添加词条”逐条录入',
            style: TextStyle(fontSize: 12.5, color: AppColors.textFaint),
          ),
          const SizedBox(height: 16),
          GradientButton(
            label: '添加第一个词条',
            icon: Icons.add_rounded,
            expand: false,
            height: 48,
            onPressed: _addEntry,
          ),
        ],
      ),
    );
  }
}
