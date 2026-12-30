import 'package:flutter/material.dart';

import '../../services/sound_service.dart';
import '../../theme/app_theme.dart';
import 'glass_card.dart';

/// 主操作按钮：渐变填充 + 轻投影 + 按压缩放。
class GradientButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;
  final Gradient? gradient;
  final double height;
  final bool expand;

  const GradientButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.gradient,
    this.height = 56,
    this.expand = true,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !loading;
    final bg = enabled ? (gradient ?? AppGradients.primary) : null;
    final foreground = enabled ? const Color(0xFF1A1205) : AppColors.textFaint;

    final content = AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 22),
      decoration: BoxDecoration(
        gradient: bg,
        color: enabled ? null : const Color(0x18FFFFFF),
        borderRadius: BorderRadius.circular(18),
        border: enabled ? null : Border.all(color: AppColors.border),
        boxShadow: enabled
            ? [
                BoxShadow(
                  color: (gradient == null ? AppColors.primary : AppColors.secondary)
                      .withValues(alpha: 0.28),
                  blurRadius: 22,
                  offset: const Offset(0, 10),
                ),
              ]
            : null,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        children: [
          if (loading)
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: enabled ? const Color(0xFF1A1205) : AppColors.textDim,
              ),
            )
          else if (icon != null)
            Icon(icon, size: 20, color: foreground),
          if (loading || icon != null) const SizedBox(width: 8),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: foreground,
                fontSize: 16,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.4,
              ),
            ),
          ),
        ],
      ),
    );

    final tappable = ScaleTap(
      pressedScale: 0.97,
      onTap: enabled
          ? () {
              SoundService.play(SoundCue.tap, haptic: true);
              onPressed!.call();
            }
          : null,
      child: content,
    );

    if (!expand) return tappable;
    return SizedBox(width: double.infinity, child: tappable);
  }
}

/// 次级按钮：描边玻璃风格。
class GhostButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final Color? color;
  final double height;
  final bool expand;

  const GhostButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.color,
    this.height = 48,
    this.expand = false,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final tint = color ?? AppColors.text;
    final child = ScaleTap(
      pressedScale: 0.96,
      onTap: enabled
          ? () {
              SoundService.play(SoundCue.tap, haptic: true);
              onPressed!.call();
            }
          : null,
      child: Container(
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: tint.withValues(alpha: enabled ? 0.10 : 0.04),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: tint.withValues(alpha: enabled ? 0.28 : 0.10)),
        ),
        child: Row(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18, color: enabled ? tint : AppColors.textFaint),
              const SizedBox(width: 7),
            ],
            // 窄屏（如 360dp 宽）下按钮被压缩时按比例缩小文字，而不是溢出
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    color: enabled ? tint : AppColors.textFaint,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (!expand) return child;
    return SizedBox(width: double.infinity, child: child);
  }
}
