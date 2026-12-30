import 'package:flutter/material.dart';

/// 统一的页面切换：淡入 + 轻微上滑。
Route<T> appRoute<T>(Widget page, {Duration duration = const Duration(milliseconds: 420)}) {
  return PageRouteBuilder<T>(
    transitionDuration: duration,
    reverseTransitionDuration: const Duration(milliseconds: 280),
    pageBuilder: (context, animation, secondaryAnimation) => page,
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.05),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// 入场渐显动画（用于列表项 / 卡片依次进场）。
class FadeSlideIn extends StatelessWidget {
  final Widget child;
  final int index;
  final Duration baseDelay;

  const FadeSlideIn({
    super.key,
    required this.child,
    this.index = 0,
    this.baseDelay = const Duration(milliseconds: 45),
  });

  @override
  Widget build(BuildContext context) {
    final delay = baseDelay * index.clamp(0, 12);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: Duration(milliseconds: 380) + delay,
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        // 用整体进度模拟“延迟后开始”的错峰效果
        final total = 380 + delay.inMilliseconds;
        final local = ((value * total - delay.inMilliseconds) / 380).clamp(0.0, 1.0);
        final eased = Curves.easeOutCubic.transform(local);
        return Opacity(
          opacity: eased,
          child: Transform.translate(
            offset: Offset(0, 18 * (1 - eased)),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}
