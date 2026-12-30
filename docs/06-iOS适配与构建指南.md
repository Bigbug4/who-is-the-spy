# iOS / iPhone 适配说明与构建指南

- **日期**：2026-12-30
- **对应版本**：v1.2.0（`pubspec` `1.2.0+3`；iOS 上 `CFBundleShortVersionString = 1.2.0`、`CFBundleVersion = 3`）
- **结论**：项目**本身就是一个完整的 Flutter iOS 工程**（`ios/` 下有 `Runner.xcodeproj`、插件注册、App 图标、启动屏），Dart 业务代码也已是跨平台实现；本次补齐了 iOS 侧配置与一个会导致 iPhone 无法替换音效的兼容性 Bug。**但 iOS 产物必须在 macOS + Xcode 上编译/签名**——当前开发机是 Windows，无法在本机编译，已通过 GitHub Actions 的 macOS runner 实测编译通过（见 §3）；签名安装与真机实测仍需按 §2/§5 完成。

---

## 1. 本次为 iPhone 做的适配

| 项 | 改动 | 原因 |
|---|---|---|
| Bundle Identifier | `com.example.uncoverAgent` → `com.mistydissipate.uncoveragent`（RunnerTests 同步为 `.RunnerTests`） | 与 Android `applicationId` 一致，去掉模板默认包名；上架/签名不能与他人冲突时可再改成自己的反向域名 |
| **自定义音效选择（关键 Bug）** | `lib/screens/sound_settings_screen.dart` 抽出 `audioFileTypeGroup`，在 `extensions`/`mimeTypes` 之外补充 `uniformTypeIdentifiers`（`public.audio`、`public.mp3`、`public.mpeg-4-audio`、`com.microsoft.waveform-audio`、`public.aac-audio`、`org.xiph.flac`、`org.xiph.ogg-audio`） | `file_selector_ios` 只认 UTI，且**强制校验 `uniformTypeIdentifiers` 非空**，否则 `openFile` 直接抛 `ArgumentError`——不修的话 iPhone 上点「替换」必然失败 |
| 屏幕方向 | iPhone：`UISupportedInterfaceOrientations` 改为仅 `Portrait` + `PortraitUpsideDown`；iPad 保持四向 | 与 `main.dart` 的 `_configureOrientationPolicy()`（手机竖屏、平板任意）一致，避免启动瞬间旋屏 |
| 反馈邮件 / 外部链接 | `LSApplicationQueriesSchemes` 新增 `mailto`、`https`、`http` | iOS 上 `canLaunchUrl(mailto)` 未在 plist 声明时恒返回 false，反馈功能会失效（对应 Android Manifest 的 `<queries>`） |
| 系统界面风格 | `UIUserInterfaceStyle = Dark` | App 只有深色主题，强制系统组件（键盘、弹窗、文件选择器）也走深色 |
| 本地化声明 | `CFBundleLocalizations = [zh-Hans, en]` | 让系统识别中文为主语言（显示名已是「谁是卧底助手」） |
| 出口合规 | `ITSAppUsesNonExemptEncryption = false` | 仅使用系统 HTTPS，上架时免去每次构建的加密问卷 |
| 启动屏 | `LaunchScreen.storyboard` 背景色由白改为 `#0B1020`（与 App 背景一致） | 消除深色 App 启动前的白屏闪烁 |
| App 图标 | 沿用已有 `AppIcon.appiconset`（含 1024×1024 营销图标，无 alpha 通道） | 原图标就是「谁是卧底助手」品牌图，iPhone/iPad 各尺寸齐全 |
| Xcode 工程 | `ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS` 由错误的 `AppIcon` 修正为 `YES`（2 处） | 原工程疑似批量替换误伤，属于非法取值 |
| CocoaPods | 新增 `ios/Podfile`，`platform :ios, '13.0'` | 与 `IPHONEOS_DEPLOYMENT_TARGET = 13.0` 对齐；6 个 iOS 插件由 `flutter_install_all_ios_pods` 自动接入 |
| 构建自动化 | 新增 `.github/workflows/ios-unsigned.yml`（手动触发 / `v*` tag 触发） | 无 Mac 时可在 GitHub 的 macOS runner 上产出未签名 IPA |

**已确认无需额外权限**：自定义音效走系统文档选择器（`UIDocumentPickerViewController`），不需要相册/麦克风权限；`audioplayers` 只播本地资源与 App 私有目录文件，不访问媒体库。

### iOS 插件清单（已注册进 `GeneratedPluginRegistrant`）

`audioplayers_darwin 6.4.0`、`file_selector_ios 0.5.3+6`、`path_provider_foundation 2.6.0`、`shared_preferences_foundation 2.5.7`、`url_launcher_ios 6.4.2`、`package_info_plus 8.3.1` —— 全部原生支持 iOS。

---

## 2. 在有 Mac 的机器上构建（推荐路径）

前置：macOS + Xcode（满足 Flutter 3.41.9 要求，建议最新稳定版）、Flutter **3.41.9**、CocoaPods；国内网络可设 `PUB_HOSTED_URL=https://pub.flutter-io.cn`。

```bash
# 1. 拉依赖（首次会生成 ios/Flutter/Generated.xcconfig 等）
flutter pub get

# 2. 安装 iOS 原生依赖（首次或插件变更后；flutter build 也会自动执行）
cd ios && pod install && cd ..

# 3. 真机调试（先在 Xcode 里选好 Team，见下）
open ios/Runner.xcworkspace
# 或命令行：flutter run --release -d <iPhone 设备 id>
```

**签名设置**（Xcode → `Runner` target → Signing & Capabilities）：
1. 勾选 *Automatically manage signing*，选择你的 Team：
   - 免费 Apple ID：可真机安装，但描述文件 7 天过期，需要重新签名；
   - 付费开发者账号（$99/年）：可 TestFlight / App Store。
2. Bundle Identifier 默认已是 `com.mistydissipate.uncoveragent`；如已被占用，改成你自己的反向域名（同步改 `project.pbxproj` 中 Runner 与 RunnerTests 三处）。

**出正式包**：

```bash
flutter build ipa --release --dart-define=GITHUB_REPO=Bigbug4/who-is-the-spy
# 产物：build/ios/ipa/*.ipa —— 用 Xcode Organizer 或 Transporter 上传 TestFlight / App Store
```

**只要未签名包 / 自己侧载**：

```bash
flutter build ios --release --no-codesign --dart-define=GITHUB_REPO=Bigbug4/who-is-the-spy
# 产物：build/ios/iphoneos/Runner.app → 用 Sideloadly / AltStore 以个人 Apple ID 签名安装
```

> 注意：**未签名 IPA 不能直接装到未越狱 iPhone**。没有 Mac 时，用 Sideloadly（Windows 可用）或 AltStore 对未签名 IPA 重新签名；或者用 `flutter build ipa` 导出的已签名 IPA。免费账号签名的 App 7 天后需重签。

---

## 3. 没有 Mac：用 GitHub Actions 产出未签名 IPA

已添加工作流 `.github/workflows/ios-unsigned.yml`：
- 触发：仓库 **Actions → iOS 未签名构建 → Run workflow**，或推送 `v*` 标签；
- 步骤：`subosito/flutter-action` 安装 Flutter 3.41.9 → `flutter pub get` → `flutter build ios --release --no-codesign` → 打包 `Payload/Runner.app` 为 `Runner-unsigned.ipa` → 上传 artifact；
- 下载后：用 Sideloadly（Windows/macOS 都可用）拖入该 IPA，输入自己的 Apple ID 重签并安装到 iPhone（需在 iPhone 设置 → 通用 → VPN与设备管理 中信任开发者证书）。

**实测结果（2026-12-30，run [52714166933](https://github.com/Bigbug4/who-is-the-spy/actions/runs/52714166933)）**：
- 触发方式：`workflow_dispatch`（main 分支 `adfca7b`）；
- 全部步骤通过：Checkout → Setup Flutter 3.41.9 → Pub get → **Build iOS (release, no codesign)** → Package unsigned IPA → Upload artifact，总耗时约 3.5 分钟；
- 产物 artifact `ios-unsigned-ipa`：13,392,863 字节（`Runner-unsigned.ipa`，未签名）；
- 结论：iOS 工程在 Xcode + Flutter 3.41.9 下可正常编译（6 个插件、Podfile、Asset Catalog、Info.plist 均通过），仅缺签名/真机运行验证。

---

## 4. iOS 与 Android 的行为差异（使用/测试时留意）

- **静音拨片**：`audioplayers` 在 iOS 默认使用 `AVAudioSession` 的 `.playback` 分类，**拨到静音不会静音 App 音效**（对聚会外放是好事）；不想出声就点 App 内喇叭一键静音。
- **文件选择**：iOS 走系统「文件」选择器，音频文件需要先在「文件」App / iCloud Drive 里；`.import` 方式会把文件复制到 App 沙盒临时目录后再读取，因此不需要额外权限。
- **更新与分发**：`UpdateService` 只负责打开 GitHub Release 页面；iOS 不能安装 APK，正式分发走 App Store / TestFlight / 自签 IPA。
- **触感**：`HapticFeedback` 在 iPhone 上映射为 Taptic Engine 反馈，手感与 Android 略有差异。
- **状态栏**：深色主题下状态栏为浅色文字（`statusBarBrightness: dark`），与 Android 一致。
- **音量提示**：iOS 外放音效会占用「媒体音量」，首次播放后建议用机身音量键调整。

---

## 5. 真机回归清单（iPhone，待有设备后逐项确认）

1. 安装：Xcode 真机运行 / 免费签名自签，桌面图标为「谁是卧底助手」品牌图，应用名中文正确。
2. 启动：深色启动屏（无白屏闪烁）→ 设置页；手机竖屏锁定，iPad 可旋转。
3. 设置页底部版本号 `谁是卧底助手 · v1.2.0（Build 3）`；「音效与关于」关于卡片显示版本/包名 `com.mistydissipate.uncoveragent`。
4. 音效：三套包试听与切换、错杀平民/卧底出局/白板出局/平票/平民胜利/卧底胜利音效、`Silent` 开关不受影响；一键静音与恢复。
5. 自定义替换：点「替换」→ 系统「文件」选择器只显示音频文件 → 选中 mp3/wav 后成功替换、可试听、可恢复默认；超过 3MB 有中文提示。
6. 反馈邮件：设置页反馈 → 能拉起「邮件」App 并带好主题与日志正文（验证 `LSApplicationQueriesSchemes` 生效）。
7. 系统组件：键盘、弹窗、文件选择器均为深色（`UIUserInterfaceStyle = Dark`）。
8. 安全区：刘海/灵动岛与底部 Home 指示条不遮挡标题栏、翻牌卡片与底部按钮。

---

## 6. 风险与备注

- **编译已验证，真机未实测**：Windows 无法运行 Xcode / iOS 模拟器；iOS 编译通过 GitHub Actions 的 macOS runner 实测成功（见 §3），Dart 侧 UTI 配置有单测覆盖；签名安装与真机交互仍需按 §2/§5 在 iPhone 上确认。
- **免费账号限制**：7 天有效期、最多 3 个 App；TestFlight 需付费账号。
- **Bundle ID**：`com.mistydissipate.uncoveragent` 与 Android 一致；若 App Store Connect 已被占用，请改 `project.pbxproj`（Runner 与 RunnerTests）。
- **版本号**：iOS 的版本号来自 `pubspec.yaml` 的 `version`（`FLUTTER_BUILD_NAME` / `FLUTTER_BUILD_NUMBER`），升级时两端自动一致。
