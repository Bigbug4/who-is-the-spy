import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../services/sound_service.dart';
import '../theme/app_theme.dart';
import '../utils/page_transitions.dart';
import '../widgets/common/app_background.dart';
import '../widgets/common/glass_card.dart';
import '../widgets/common/gradient_button.dart';
import '../widgets/common/sound_toggle_button.dart';

/// 用户从系统文件选择器挑选到的音频文件。
class PickedSoundFile {
  final String name;
  final List<int> bytes;

  const PickedSoundFile({required this.name, required this.bytes});
}

/// 音频文件选择函数（可注入，便于测试）。
typedef SoundFilePicker = Future<PickedSoundFile?> Function();

/// 自定义音效的文件类型过滤（一套配置覆盖 Android / iOS / 桌面端）：
/// - [XTypeGroup.extensions]：Android、macOS、Windows、Linux 用扩展名过滤；
/// - [XTypeGroup.mimeTypes]：Android 给系统文件选择器的 MIME 过滤；
/// - [XTypeGroup.uniformTypeIdentifiers]：iOS 必填——file_selector_ios 会直接校验 UTI 列表非空，
///   缺省时 `openFile` 会抛 ArgumentError（导致 iPhone 上无法替换音效）。
const XTypeGroup audioFileTypeGroup = XTypeGroup(
  label: '音频文件',
  extensions: <String>['mp3', 'wav', 'ogg', 'm4a', 'aac', 'flac'],
  mimeTypes: <String>['audio/*'],
  uniformTypeIdentifiers: <String>[
    'public.audio',
    'public.mp3',
    'public.mpeg-4-audio',
    'com.microsoft.waveform-audio',
    'public.aac-audio',
    'org.xiph.flac',
    'org.xiph.ogg-audio',
  ],
);

/// 「音效与关于」页：总开关、风格音效包切换与试听、场景音效替换/恢复、版本信息与许可声明。
class SoundSettingsScreen extends StatefulWidget {
  /// 测试注入：替代系统文件选择器。
  final SoundFilePicker? pickSoundFile;

  /// 测试注入：覆盖版本信息（不传则读取 PackageInfo）。
  final String? appVersionOverride;
  final String? buildNumberOverride;
  final String? packageNameOverride;

  const SoundSettingsScreen({
    super.key,
    this.pickSoundFile,
    this.appVersionOverride,
    this.buildNumberOverride,
    this.packageNameOverride,
  });

  @override
  State<SoundSettingsScreen> createState() => _SoundSettingsScreenState();
}

class _SoundSettingsScreenState extends State<SoundSettingsScreen> {
  String? _version;
  String? _buildNumber;
  String? _packageName;
  SoundCue? _pickingCue;

  @override
  void initState() {
    super.initState();
    _version = widget.appVersionOverride;
    _buildNumber = widget.buildNumberOverride;
    _packageName = widget.packageNameOverride;
    _loadAppInfo();
  }

  Future<void> _loadAppInfo() async {
    if (_version != null && _packageName != null) return;
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() {
        _version ??= info.version;
        _buildNumber ??= info.buildNumber;
        _packageName ??= info.packageName;
      });
    } catch (_) {
      // 读取失败时界面以「—」占位，不影响其它功能。
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), duration: const Duration(milliseconds: 1800)));
  }

  // ---------------------------------------------------------------------------
  // 交互逻辑
  // ---------------------------------------------------------------------------

  Future<void> _onToggleMaster(bool value) async {
    final next = await SoundService.setEnabled(value);
    _showSnack(next ? '音效已开启' : '音效已关闭，游戏全程静音');
  }

  Future<void> _selectPack(SoundPack pack) async {
    final changed = await SoundService.selectPack(pack.id);
    if (!changed) return;
    SoundService.previewPackCue(pack.id, pack.previewCue);
    _showSnack('已切换到「${pack.name}」');
  }

  void _previewCue(SoundCue cue) {
    SoundService.previewCue(cue);
  }

  Future<PickedSoundFile?> _pickWithFileSelector() async {
    final file = await openFile(acceptedTypeGroups: const <XTypeGroup>[audioFileTypeGroup]);
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    return PickedSoundFile(name: file.name, bytes: bytes);
  }

  Future<void> _replaceCue(SoundCue cue) async {
    if (_pickingCue != null) return;
    setState(() => _pickingCue = cue);
    try {
      final picker = widget.pickSoundFile ?? _pickWithFileSelector;
      final picked = await picker();
      if (picked == null) return;
      await SoundService.importCustomSound(cue, fileName: picked.name, bytes: picked.bytes);
      if (!mounted) return;
      _showSnack('已把「${cue.label}」替换为 ${picked.name}，来听听效果');
      _previewCue(cue);
    } on ArgumentError catch (error) {
      if (mounted) _showSnack(error.message.toString());
    } catch (error) {
      if (mounted) _showSnack('选择音频失败：$error');
    } finally {
      if (mounted) setState(() => _pickingCue = null);
    }
  }

  Future<void> _restoreCue(SoundCue cue) async {
    await SoundService.clearCustomSound(cue);
    if (!mounted) return;
    _showSnack('「${cue.label}」已恢复为内置音效');
    _previewCue(cue);
  }

  Future<void> _clearAllCustom() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('清空全部自定义音效？'),
        content: const Text('所有场景都会恢复为当前音效包的内置音效。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('清空')),
        ],
      ),
    );
    if (confirmed != true) return;
    await SoundService.clearAllCustomSounds();
    if (mounted) _showSnack('已清空全部自定义音效');
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  IconData _categoryIcon(SoundCategory category) {
    switch (category) {
      case SoundCategory.ui:
        return Icons.touch_app_rounded;
      case SoundCategory.elimination:
        return Icons.theater_comedy_rounded;
      case SoundCategory.result:
        return Icons.emoji_events_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppBackground(
      glowA: AppColors.secondary,
      glowB: AppColors.primary,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('音效与关于'),
          actions: const [
            SoundToggleButton(),
            SizedBox(width: 4),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
                children: [
                  _buildMasterCard(),
                  const SizedBox(height: 18),
                  _buildSectionTitle('风格音效包', '${SoundPacks.all.length} 套 · 点「使用这套」立即全局切换'),
                  const SizedBox(height: 10),
                  for (var i = 0; i < SoundPacks.all.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: FadeSlideIn(index: i, child: _buildPackCard(SoundPacks.all[i])),
                    ),
                  const SizedBox(height: 8),
                  _buildSectionTitle('场景音效', '可试听 · 可替换为本地音频 · 可一键恢复默认'),
                  const SizedBox(height: 10),
                  for (final category in SoundCategory.values) _buildCueGroup(category),
                  ValueListenableBuilder<Map<SoundCue, String>>(
                    valueListenable: SoundService.customNotifier,
                    builder: (context, custom, _) {
                      if (custom.isEmpty) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(top: 2, bottom: 6),
                        child: Center(
                          child: TextButton.icon(
                            onPressed: _clearAllCustom,
                            icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                            label: Text('清空全部自定义音效（${custom.length}）'),
                            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 14),
                  _buildSectionTitle('关于', '版本信息与素材声明'),
                  const SizedBox(height: 10),
                  _buildAboutCard(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title, String hint) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            hint,
            textAlign: TextAlign.right,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11, color: AppColors.textFaint),
          ),
        ),
      ],
    );
  }

  Widget _buildMasterCard() {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(Icons.graphic_eq_rounded, color: AppColors.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('搞笑音效', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                const SizedBox(height: 3),
                ValueListenableBuilder<bool>(
                  valueListenable: SoundService.enabledNotifier,
                  builder: (context, enabled, _) => ValueListenableBuilder<String>(
                    valueListenable: SoundService.packNotifier,
                    builder: (context, packId, _) {
                      final pack = SoundPacks.byId(packId);
                      return Text(
                        enabled
                            ? '已开启 · 当前：${pack.emoji} ${pack.name} · ${SoundCue.values.length} 个场景'
                            : '已关闭 · 游戏全程静音，随时可以再打开',
                        style: const TextStyle(fontSize: 12, color: AppColors.textDim, height: 1.35),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: SoundService.enabledNotifier,
            builder: (context, enabled, _) => Tooltip(
              message: '音效总开关',
              child: Switch(value: enabled, onChanged: _onToggleMaster),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPackCard(SoundPack pack) {
    return ValueListenableBuilder<String>(
      valueListenable: SoundService.packNotifier,
      builder: (context, activeId, _) {
        final selected = activeId == pack.id;
        return GlassCard(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          borderColor: selected ? AppColors.primary.withValues(alpha: 0.55) : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0x14FFFFFF),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Text(pack.emoji, style: const TextStyle(fontSize: 22)),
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
                                pack.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                              ),
                            ),
                            if (selected) ...[
                              const SizedBox(width: 8),
                              const PillTag(label: '使用中', color: AppColors.primary, icon: Icons.check_circle_rounded),
                            ],
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          pack.tagline,
                          style: const TextStyle(fontSize: 12, color: AppColors.secondary, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                pack.description,
                style: const TextStyle(fontSize: 12.5, color: AppColors.textDim, height: 1.5),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Icon(Icons.verified_outlined, size: 14, color: AppColors.textFaint),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      pack.license,
                      style: const TextStyle(fontSize: 11.5, color: AppColors.textFaint),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: GhostButton(
                      label: '试听',
                      icon: Icons.play_circle_outline_rounded,
                      expand: true,
                      height: 42,
                      onPressed: () => SoundService.previewPackCue(pack.id, pack.previewCue),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: selected
                        ? GhostButton(
                            label: '正在使用',
                            icon: Icons.check_rounded,
                            expand: true,
                            height: 42,
                            color: AppColors.primary,
                            onPressed: null,
                          )
                        : GradientButton(
                            label: '使用这套',
                            icon: Icons.swap_horiz_rounded,
                            height: 42,
                            onPressed: () => _selectPack(pack),
                          ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCueGroup(SoundCategory category) {
    final cues = SoundCue.values.where((cue) => cue.category == category).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 8),
          child: Row(
            children: [
              Icon(_categoryIcon(category), size: 16, color: AppColors.violet),
              const SizedBox(width: 6),
              Text(
                category.label,
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AppColors.textDim),
              ),
            ],
          ),
        ),
        for (final cue in cues)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _buildCueCard(cue, category),
          ),
        const SizedBox(height: 6),
      ],
    );
  }

  Widget _buildCueCard(SoundCue cue, SoundCategory category) {
    return ValueListenableBuilder<String>(
      valueListenable: SoundService.packNotifier,
      builder: (context, packId, _) => ValueListenableBuilder<Map<SoundCue, String>>(
        valueListenable: SoundService.customNotifier,
        builder: (context, custom, _) {
          final pack = SoundPacks.byId(packId);
          final clip = pack.clipFor(cue);
          final customName = custom[cue];
          final busy = _pickingCue == cue;
          return GlassCard(
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            radius: 18,
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: AppColors.violet.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(_categoryIcon(category), size: 18, color: AppColors.violet),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              cue.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                            ),
                          ),
                          if (customName != null) ...[
                            const SizedBox(width: 6),
                            const PillTag(label: '自定义', color: AppColors.secondary),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        cue.scene,
                        style: const TextStyle(fontSize: 11.5, color: AppColors.textDim, height: 1.35),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        customName != null
                            ? '来源：本地文件 $customName'
                            : '资源：assets/${clip.asset}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 10.5, color: AppColors.textFaint, height: 1.3),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: '试听：${cue.label}',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.play_circle_outline_rounded, color: AppColors.primary, size: 22),
                  onPressed: () => _previewCue(cue),
                ),
                IconButton(
                  tooltip: '替换：${cue.label}',
                  visualDensity: VisualDensity.compact,
                  icon: busy
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.folder_open_rounded, color: AppColors.secondary, size: 20),
                  onPressed: _pickingCue == null ? () => _replaceCue(cue) : null,
                ),
                SizedBox(
                  width: 38,
                  child: customName != null
                      ? IconButton(
                          tooltip: '恢复默认：${cue.label}',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.restart_alt_rounded, color: AppColors.textDim, size: 20),
                          onPressed: () => _restoreCue(cue),
                        )
                      : null,
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildAboutCard() {
    final version = _version ?? '—';
    final versionLine = _buildNumber != null && _buildNumber!.isNotEmpty
        ? 'v$version（Build $_buildNumber）'
        : 'v$version';
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  gradient: AppGradients.primary,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(Icons.visibility_rounded, color: Color(0xFF0B1020), size: 26),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('谁是卧底助手', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    SizedBox(height: 2),
                    Text('聚会桌游主持助手', style: TextStyle(fontSize: 12, color: AppColors.textDim)),
                  ],
                ),
              ),
              PillTag(label: versionLine, color: AppColors.primary, icon: Icons.sell_rounded),
            ],
          ),
          const SizedBox(height: 14),
          _infoRow('版本', versionLine),
          _infoRow('包名', _packageName ?? '—'),
          _infoRow('引擎', 'Flutter 3.41.9 · Dart 3.11.5'),
          _infoRow('音效', '${SoundPacks.all.length} 套内置音效包 · ${SoundCue.values.length} 个场景'),
          const SizedBox(height: 10),
          const Text(
            '素材声明：内置音效由本项目用程序合成（等效 CC0，可自由使用、无需署名），不含任何第三方采样。'
            '若你通过「替换」或修改资源引入了第三方素材（例如 Pixabay CC0、Kevin MacLeod CC BY 4.0），'
            '请遵守对应许可；CC BY 素材需要在这里补充署名信息。',
            style: TextStyle(fontSize: 11.5, color: AppColors.textFaint, height: 1.5),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 48,
            child: Text(label, style: const TextStyle(fontSize: 12, color: AppColors.textFaint)),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 12.5, color: AppColors.textDim, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}
