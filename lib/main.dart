import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'screens/setup_screen.dart' as setup;
import 'services/sound_service.dart';
import 'theme/app_theme.dart';
import 'utils/app_logger.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await _configureOrientationPolicy();

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.light,
      systemNavigationBarContrastEnforced: false,
    ),
  );

  FlutterError.onError = (details) {
    AppLogger.error(
      'Flutter framework error',
      name: 'Main',
      error: details.exception,
      stackTrace: details.stack,
    );
    FlutterError.presentError(details);
  };

  AppLogger.info('Application starting', name: 'Main');
  await SoundService.init();
  runApp(const MyApp());
}

// 判断设备类型并设置屏幕方向，平板允许所有方向，手机仅允许竖屏
Future<void> _configureOrientationPolicy() async {
  final view = WidgetsBinding.instance.platformDispatcher.views.first;
  final logicalSize = view.physicalSize / view.devicePixelRatio;
  final isTablet = logicalSize.shortestSide >= 600; // 认为超过600就是pad端

  if (isTablet) {
    await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    return;
  }

  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '谁是卧底助手',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.dark,
      // 限制系统字体缩放范围，避免极端字号把卡片布局撑破
      builder: (context, child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            textScaler: media.textScaler.clamp(minScaleFactor: 0.9, maxScaleFactor: 1.15),
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
      initialRoute: '/',
      routes: {
        '/': (context) => const setup.SetupScreen(),
      },
    );
  }
}
