import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/sound_service.dart';
import '../services/word_bank_parser.dart';
import '../services/word_pool_service.dart';
import '../theme/app_theme.dart';
import '../widgets/common/app_background.dart';
import '../widgets/common/glass_card.dart';
import '../widgets/common/gradient_button.dart';

/// 智能导入：复制 AI 提示词 → 粘贴 AI 输出 → 自动解析预览 → 一键导入用户词库。
class SmartImportScreen extends StatefulWidget {
  const SmartImportScreen({super.key});

  @override
  State<SmartImportScreen> createState() => _SmartImportScreenState();
}

class _SmartImportScreenState extends State<SmartImportScreen> {
  static const List<int> _countOptions = [20, 30, 50];

  final TextEditingController _topicController = TextEditingController();
  final TextEditingController _inputController = TextEditingController();
  final TextEditingController _nameController = TextEditingController();

  ParsedBankPreview? _preview;
  String? _error;
  bool _importing = false;
  int _promptCount = 30;
  bool _promptExpanded = false;

  @override
  void initState() {
    super.initState();
    _inputController.addListener(_onInputChanged);
  }

  @override
  void dispose() {
    _inputController.removeListener(_onInputChanged);
    _topicController.dispose();
    _inputController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  void _onInputChanged() {
    if (_preview != null || _error != null) {
      setState(() {
        _preview = null;
        _error = null;
      });
    }
  }

  String get _prompt => WordBankSmartParser.buildAiPromptTemplate(
        topic: _topicController.text,
        count: _promptCount,
      );

  Future<void> _copyPrompt() async {
    await Clipboard.setData(ClipboardData(text: _prompt));
    if (!mounted) return;
    SoundService.play(SoundCue.confirm, haptic: true);
    _showSnack('提示词已复制，发给 AI 后再把结果整段粘贴回来');
  }

  void _parse() {
    FocusScope.of(context).unfocus();
    final raw = _inputController.text;
    if (raw.trim().isEmpty) {
      setState(() {
        _preview = null;
        _error = '请先把 AI 生成的词库文本粘贴到上方输入框';
      });
      return;
    }

    try {
      final preview = WordBankSmartParser.parse(raw);
      final suggestedName = preview.detectedName ?? '';
      setState(() {
        _preview = preview;
        _error = null;
        _nameController.text = suggestedName.isNotEmpty ? suggestedName : '我的词库';
      });
      SoundService.play(SoundCue.confirm, haptic: true);
    } on FormatException catch (error) {
      setState(() {
        _preview = null;
        _error = error.message;
      });
      SoundService.play(SoundCue.eliminateBlank);
    } catch (error) {
      setState(() {
        _preview = null;
        _error = '解析失败：$error';
      });
    }
  }

  Future<void> _import() async {
    final preview = _preview;
    if (preview == null || _importing) return;
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '请填写词库名称');
      return;
    }

    setState(() {
      _importing = true;
      _error = null;
    });

    try {
      final bank = WordPoolService.buildUserBankFromPreview(preview, nameOverride: name);
      await WordPoolService.saveUserBank(bank);
      SoundService.play(SoundCue.winCivilian, haptic: true);
      if (!mounted) return;
      Navigator.of(context).pop(bank);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _importing = false;
        _error = '保存失败：$error';
      });
    }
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
        appBar: AppBar(title: const Text('智能导入词库')),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildPromptCard(),
                    const SizedBox(height: 14),
                    _buildInputCard(),
                    if (_error != null) ...[
                      const SizedBox(height: 14),
                      _buildErrorBox(),
                    ],
                    if (_preview != null) ...[
                      const SizedBox(height: 14),
                      _buildPreviewCard(_preview!),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPromptCard() {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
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
                  color: AppColors.secondary.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                ),
                child: const Text(
                  '1',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.secondary),
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text('让 AI 帮你出题（可选）', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            '不知道写什么主题？填一个主题和数量，复制提示词发给豆包、元宝等 AI，再把 AI 的回答整段粘贴到下面即可。',
            style: TextStyle(fontSize: 12.5, color: AppColors.textDim, height: 1.5),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _topicController,
            maxLength: 12,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: '主题（留空默认「美食」）',
              hintText: '例如：露营、90 年代怀旧、大学宿舍',
              counterText: '',
              prefixIcon: Icon(Icons.lightbulb_outline_rounded, size: 19),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const Text('词对数量', style: TextStyle(fontSize: 12.5, color: AppColors.textDim)),
              const SizedBox(width: 10),
              for (final count in _countOptions) ...[
                ScaleTap(
                  onTap: () => setState(() => _promptCount = count),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: _promptCount == count
                          ? AppColors.secondary.withValues(alpha: 0.2)
                          : const Color(0x10FFFFFF),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: _promptCount == count
                            ? AppColors.secondary.withValues(alpha: 0.6)
                            : AppColors.border,
                      ),
                    ),
                    child: Text(
                      '$count 组',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: _promptCount == count ? AppColors.secondary : AppColors.textDim,
                      ),
                    ),
                  ),
                ),
                if (count != _countOptions.last) const SizedBox(width: 8),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: GhostButton(
                  label: '复制 AI 提示词',
                  icon: Icons.copy_rounded,
                  color: AppColors.secondary,
                  expand: true,
                  onPressed: _copyPrompt,
                ),
              ),
              const SizedBox(width: 8),
              TextButton.icon(
                onPressed: () => setState(() => _promptExpanded = !_promptExpanded),
                icon: Icon(
                  _promptExpanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                  size: 18,
                ),
                label: Text(_promptExpanded ? '收起提示词' : '查看提示词'),
              ),
            ],
          ),
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 200),
            crossFadeState: _promptExpanded ? CrossFadeState.showFirst : CrossFadeState.showSecond,
            firstChild: Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0x0FFFFFFF),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: SelectableText(
                _prompt,
                style: const TextStyle(fontSize: 12, height: 1.6, color: AppColors.textDim),
              ),
            ),
            secondChild: const SizedBox(width: double.infinity),
          ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  Widget _buildInputCard() {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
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
                  color: AppColors.primary.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                ),
                child: const Text(
                  '2',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.primary),
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text('粘贴词库文本', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ),
              const PillTag(label: '支持多种格式', color: AppColors.textDim),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _inputController,
            minLines: 8,
            maxLines: 14,
            keyboardType: TextInputType.multiline,
            textInputAction: TextInputAction.newline,
            style: const TextStyle(fontSize: 13.5, height: 1.55),
            decoration: const InputDecoration(
              hintText: '词库名：深夜食堂\n\n火锅 - 串串香\n小笼包 - 灌汤包\n螺蛳粉 - 酸辣粉\n\n'
                  '支持：每行“平民词 - 卧底词”、平民/卧底标签、表格、JSON、TOML，\nAI 生成的解释文字会自动忽略。',
              hintMaxLines: 8,
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            '解析规则：每行一组词，前一个词是平民词，后一个是卧底词；同一组的两词重复时会自动去重。',
            style: TextStyle(fontSize: 11.5, color: AppColors.textFaint, height: 1.45),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (_inputController.text.isNotEmpty)
                GhostButton(
                  label: '清空',
                  icon: Icons.clear_all_rounded,
                  onPressed: () {
                    _inputController.clear();
                    setState(() {
                      _preview = null;
                      _error = null;
                    });
                  },
                ),
              if (_inputController.text.isNotEmpty) const SizedBox(width: 10),
              Expanded(
                child: GradientButton(
                  label: '智能解析',
                  icon: Icons.auto_awesome_rounded,
                  onPressed: _parse,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildErrorBox() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.danger.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.danger.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline_rounded, color: AppColors.danger, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _error!,
              style: const TextStyle(fontSize: 13, color: AppColors.danger, height: 1.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPreviewCard(ParsedBankPreview preview) {
    final dedupNote = preview.duplicateCount > 0 ? ' · 已去重 ${preview.duplicateCount} 组' : '';
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.task_alt_rounded, color: AppColors.success, size: 20),
              const SizedBox(width: 8),
              const Expanded(
                child: Text('解析完成', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ),
              PillTag(label: preview.formatLabel, color: AppColors.secondary),
              const SizedBox(width: 6),
              PillTag(label: '${preview.pairs.length} 组$dedupNote', color: AppColors.success, filled: false),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _nameController,
            maxLength: 20,
            decoration: const InputDecoration(
              labelText: '词库名称',
              counterText: '',
              prefixIcon: Icon(Icons.drive_file_rename_outline_rounded, size: 19),
            ),
          ),
          if (preview.skippedLines.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.primary.withValues(alpha: 0.25)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.info_outline_rounded, size: 16, color: AppColors.primary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '有 ${preview.skippedLines.length} 行内容未导入（不影响其他词对）',
                          style: const TextStyle(fontSize: 12, color: AppColors.primary, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  for (final line in preview.skippedLines.take(5))
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        '· $line',
                        style: const TextStyle(fontSize: 11.5, color: AppColors.textDim, height: 1.4),
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          const Text('词对预览', style: TextStyle(fontSize: 12.5, color: AppColors.textDim)),
          const SizedBox(height: 8),
          Container(
            constraints: const BoxConstraints(maxHeight: 250),
            decoration: BoxDecoration(
              color: const Color(0x0AFFFFFF),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: ListView.separated(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(vertical: 4),
              itemCount: preview.pairs.length,
              separatorBuilder: (_, _) => const Divider(height: 1, indent: 14, endIndent: 14),
              itemBuilder: (context, index) {
                final pair = preview.pairs[index];
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 26,
                        child: Text(
                          '${index + 1}',
                          style: const TextStyle(fontSize: 11.5, color: AppColors.textFaint),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          pair.civilian,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.success),
                        ),
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Icon(Icons.arrow_forward_rounded, size: 14, color: AppColors.textFaint),
                      ),
                      Expanded(
                        child: Text(
                          pair.undercover,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.danger),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 14),
          GradientButton(
            label: '导入到我的词库（${preview.pairs.length} 组）',
            icon: Icons.save_alt_rounded,
            loading: _importing,
            onPressed: _importing ? null : _import,
          ),
        ],
      ),
    );
  }
}
