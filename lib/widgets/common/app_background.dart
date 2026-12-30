import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// 全屏渐变背景 + 柔和光晕，所有页面的统一底。
class AppBackground extends StatelessWidget {
  final Widget child;
  final Color glowA;
  final Color glowB;

  const AppBackground({
    super.key,
    required this.child,
    this.glowA = AppColors.violet,
    this.glowB = AppColors.secondary,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(gradient: AppGradients.background),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            top: -140,
            right: -100,
            child: _Glow(color: glowA, size: 360),
          ),
          Positioned(
            top: 240,
            left: -160,
            child: _Glow(color: glowB, size: 380),
          ),
          Positioned(
            bottom: -180,
            right: -80,
            child: _Glow(color: glowA.withValues(alpha: 0.5), size: 400),
          ),
          child,
        ],
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  final Color color;
  final double size;

  const _Glow({required this.color, required this.size});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [
              color.withValues(alpha: 0.26),
              color.withValues(alpha: 0.0),
            ],
          ),
        ),
      ),
    );
  }
}
