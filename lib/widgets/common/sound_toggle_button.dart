import 'package:flutter/material.dart';

import '../../services/sound_service.dart';
import '../../theme/app_theme.dart';

/// 一键静音 / 恢复按钮：监听到 [SoundService.enabledNotifier] 自动切换图标。
///
/// 点击后立即生效（关闭时会打断正在播放的音效）并给出短暂提示；
/// 可放在任意页面的 AppBar actions 或弹窗操作区。
class SoundToggleButton extends StatelessWidget {
  /// 是否显示为紧凑尺寸（弹窗内使用）。
  final bool compact;

  const SoundToggleButton({super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: SoundService.enabledNotifier,
      builder: (context, enabled, _) {
        return IconButton(
          tooltip: enabled ? '关闭音效' : '开启音效',
          visualDensity: compact ? VisualDensity.compact : null,
          icon: Icon(
            enabled ? Icons.volume_up_rounded : Icons.volume_off_rounded,
            color: enabled ? AppColors.primary : AppColors.textFaint,
          ),
          onPressed: () async {
            final next = await SoundService.toggleEnabled();
            if (!context.mounted) return;
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(
                  content: Text(next ? '音效已开启' : '音效已关闭，点右上角喇叭可随时恢复'),
                  duration: const Duration(milliseconds: 1300),
                ),
              );
          },
        );
      },
    );
  }
}
