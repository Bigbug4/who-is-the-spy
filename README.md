# 谁是卧底助手（Uncover Agent）

**版本**：v1.2.0（pubspec `1.2.0+3`；分 abi 打包后 arm64 包 versionCode 显示为 2003 = 2000 + arm64 偏移 3）
**最后更新**：2026-12-30
**状态**：Android 可用（已发布 v1.2.0 APK）；iOS 工程与代码已适配 iPhone，需在 macOS + Xcode 上构建/签名（详见 `docs/06-iOS适配与构建指南.md`）

---

## 1. 项目简介

线下聚会用的「谁是卧底」桌游主持助手：

- 4–12 人开局，支持卧底数配置、**白板卧底**、**随机看词顺序**、**玩家昵称**
- 逐人翻牌看词（3D 翻牌动画 + 防偷看）
- 计票式投票：**平票自动进入重投**、淘汰公布身份、发言计时、投票记录、按住回看词汇
- 结算页展示胜负、本局词对、全员身份与每轮票数，一键再来一局
- 9 个官方主题词库（511 组词对）+ 用户词库（新建 / 编辑 / 导出 TOML）
- **智能导入**：把 AI（豆包、元宝等）生成的词库文本直接粘贴，自动识别成词对；内置可一键复制的 AI 提示词
- 深色霓虹视觉 + 动效 + **搞笑音效**：3 套风格包（经典整活 / 街机 8-bit / 戏精大片）× 13 个场景，名场面反差音效（错杀平民=长号哀嚎、卧底胜利=鬼祟潜行接夸张揭晓），一键静音、单场景可替换为本地音频
- **版本信息可见**：首页底部常驻 `谁是卧底助手 · v1.2.0（Build 3）`，「音效与关于」页展示版本 / 包名 / 引擎 / 素材声明

---

## 2. 目录结构

```text
lib/
├── main.dart                     # 入口：主题、竖屏策略、音效初始化
├── models/
│   └── game_models.dart          # GameRole(平民/卧底/白板)、Player、GameSetup、VoteOutcome、VoteRoundRecord
├── screens/
│   ├── setup_screen.dart         # 设置页（人数/卧底/白板/开关/词库/昵称 + 底部版本号）
│   ├── sound_settings_screen.dart# 音效与关于（总开关/音效包/13 场景替换/版本与声明）
│   ├── host_screen.dart          # 逐人看词（3D 翻牌）
│   ├── vote_screen.dart          # 计票投票/平票重投/发言计时/投票记录/忘词回看
│   ├── result_screen.dart        # 结算页
│   ├── word_bank_manage_screen.dart
│   ├── word_bank_edit_screen.dart
│   └── smart_import_screen.dart  # 智能导入（AI 提示词 + 粘贴解析预览）
├── services/
│   ├── game_service.dart         # 开局生成、票数统计、胜负判定
│   ├── word_pool_service.dart    # 词库加载/保存/导入导出
│   ├── word_bank_parser.dart     # 智能解析器 + AI 提示词模板
│   ├── sound_service.dart        # 音效播放/开关/选包/自定义替换/持久化
│   ├── sound_catalog.dart        # 场景-音效-资源路径目录（SoundCue/SoundClip/SoundPack）
│   ├── issue_report_service.dart # 邮件反馈日志
│   └── update_service.dart       # 发布页跳转 / 更新检查
├── theme/app_theme.dart          # 配色、主题、渐变
├── utils/
│   ├── app_logger.dart
│   └── page_transitions.dart     # 页面转场 / 渐显动画
└── widgets/common/               # AppBackground / GlassCard / GradientButton / ScaleTap / SoundToggleButton
assets/sounds/packs/{classic,retro,drama}/<cue>.wav   # 3 套包 × 13 场景，原创合成
assets/
├── wordbanks/                    # 9 个 TOML 词库 + index.json
└── ...
```

---

## 3. 词库与智能导入

### 3.1 官方词库（9 个，默认全部启用）

| 词库 | 难度 | 词对 | 词库 | 难度 | 词对 |
|---|---|---|---|---|---|
| 日常 | 简单 | 53 | 职场生存 | 进阶 | 45 |
| 简单易懂 | 简单 | 49 | 奇趣自然 | 进阶 | 46 |
| 大杂烩 | 简单 | 139 | 运动竞技 | 进阶 | 40 |
| 美食江湖 | 进阶 | 50 | 脑洞大开 | 烧脑 | 43 |
| 荧幕世界 | 进阶 | 46 | **合计** | | **511** |

新增词库通过 `assets/wordbanks/index.json` 注册，内置词库带 UTF-8 BOM 也能正常解析。

### 3.2 智能导入（推荐）

入口：设置页 → 管理词库 → **智能导入 / AI 出题**。

1. 填主题与数量（20/30/50），点「复制 AI 提示词」发给豆包、元宝等 AI；
2. 把 AI 的回答整段粘贴到「粘贴词库文本」，点「智能解析」；
3. 预览识别出的词库名、词对列表和忽略行说明，确认后点「导入到我的词库」。

自动识别格式（按优先级）：

| 格式 | 示例 |
|---|---|
| 逐行词对（推荐） | `火锅 - 串串香`（也支持 `vs`、`/`、`：`、`|` 等分隔符） |
| 标签行 | `平民词：火锅 卧底词：麻辣烫` 或分两行写 |
| Markdown 表格 | `\| 序号 \| 卧底词 \| 平民词 \|`（自动识别列顺序） |
| JSON | `{"name":"美食","pairs":[{"civilian":"火锅","undercover":"麻辣烫"}]}` |
| TOML | `name = "美食"` + `[[pairs]] civilian/undercover`（兼容 BOM） |

解析器会自动忽略 AI 的客套话 / 编号 / 代码块围栏 / 解释句，做同词去重与乱序去重，并列出被忽略的可疑行。提示词模板见 `WordBankSmartParser.buildAiPromptTemplate()`。

### 3.3 手动词库与 TOML 导出格式

```toml
name = "我的词库"

[[pairs]]
civilian = "苹果"
undercover = "香蕉"
```

---

## 3.4 搞笑音效（v1.2.0 新增）

- **3 套内置音效包**：`经典整活 🫠`（长号/卡祖笛/滑哨，主打尴尬反差）、`街机 8-bit 👾`（方波/三角波）、`戏精大片 🎭`（歌剧滑音/皇家号角/定音鼓），每套覆盖 13 个场景（7 个界面反馈 + 4 个淘汰名场面 + 2 个结局），全部由 `tool/gen_sound_packs.py` 原创合成（等效 CC0，无需署名），单个 0.08–2.9 秒。
- **名场面映射**：错杀平民 → 沧桑长号 / Game Over / 歌剧“噢～～”；卧底出局 → 欠揍得意 / 道具获得；白板出局 → 疑惑泄气；平票 → 重投提示；平民胜利 → 跑调欢庆号角；卧底胜利 → 鬼祟潜行接夸张“DUN DUN DUNNNN”。
- **一键关闭/跳过**：设置页开关 + 看词/投票/音效设置页 AppBar 喇叭 + 平票/淘汰弹窗 + 结算页右上角，点击即停播并全局静音。
- **自定义替换**：设置页 →「音效设置」→「音效与关于」，单场景可选本地 mp3/wav/ogg/m4a/aac/flac（≤ 3 MB）替换，落盘至应用私有目录；支持恢复默认与清空全部。也可直接覆盖 `assets/sounds/packs/<pack>/<cue>.wav`。
- **素材声明**：内置音效为原创合成；若引入第三方素材（Pixabay CC0、Kevin MacLeod CC BY 4.0 等）请把署名写入 `SoundPack.credits`，关于页会原样展示。详见 `docs/05-迭代2搞笑音效与版本信息.md`。

---

## 4. 环境与依赖

| 组件 | 版本 / 路径 | 说明 |
|---|---|---|
| Flutter | **3.41.9**（Dart 3.11.5） | `D:\Android\flutter-3.41.9\flutter`，已锁定 |
| Android SDK | `D:\Android\Sdk`（Platform 36 / 35 / 34，build-tools 36.0.0） | `ANDROID_HOME` / `ANDROID_SDK_ROOT`；Platform 35 为 `audioplayers_android` 所需 |
| JDK | 21（`D:\Android\jdk\jdk-21.0.13.1+2`） | 通过 `flutter config --jdk-dir` 指定，不改全局 JAVA_HOME |
| Gradle / AGP / Kotlin | 8.14 / 8.11.1 / 2.2.20 | 已在 `gradle-wrapper.properties`、`settings.gradle.kts` 固定 |
| NDK / CMake | 28.2.13676358 / 3.22.1 | 首次构建自动安装 |
| 包名 | `com.mistydissipate.uncoveragent` | 发布签名使用专用 keystore |

主要依赖：`audioplayers 6.7.1`（锁定，6.8+ 需 Flutter 3.44+）、`shared_preferences`、`url_launcher`、`package_info_plus`、`http`、`file_selector 1.1.0`（自定义音效选择）、`path_provider 2.1.5`（自定义音效落盘）。**已移除 `google_fonts`，全部使用系统字体，无运行时联网下载字体。**

### 环境变量（用户级已持久化）

```powershell
ANDROID_HOME=D:\Android\Sdk
ANDROID_SDK_ROOT=D:\Android\Sdk
FLUTTER_ROOT=D:\Android\flutter-3.41.9\flutter
PUB_HOSTED_URL=https://pub.flutter-io.cn
FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn
```

> 备注：当前机器未开启 Windows「开发人员模式」，Flutter 给 `windows/`、`linux/` 桌面端创建插件符号链接会失败；已执行 `flutter config --no-enable-windows-desktop --no-enable-linux-desktop` 绕过（不影响 Android/Web 构建）。开启开发人员模式后可再打开这两个开关。
> 本机 `pub.dev` 不可直连，请保持 `PUB_HOSTED_URL` 镜像配置。

---

## 5. 运行、测试与构建

```bash
flutter pub get
flutter analyze                 # 0 issue
flutter test                    # 60 个用例全部通过
```

### 构建真机 arm64 release 包

```bash
flutter build apk --release --target-platform android-arm64 --split-per-abi \
  --dart-define=GITHUB_REPO=Bigbug4/who-is-the-spy
```

产物：`build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`（只保留此包）。安装：

```bash
adb install -r build\app\outputs\flutter-apk\app-arm64-v8a-release.apk
```

### 签名

- keystore：本机路径与别名不在仓库中记录（`android/key.properties` 中 `storeFile` 指向本机 `.jks`，PKCS12，RSA 2048）
- 配置文件：`android/key.properties`（已在 `.gitignore` 中忽略，**不要提交到版本库**）
- 备份好 keystore 与密码，后续升级必须使用同一签名；证书指纹用 `apksigner verify --print-certs <apk>` 在本机查看。
- 反馈邮箱通过构建参数注入：`--dart-define=SUPPORT_EMAIL=<反馈邮箱>`（未注入时应用内反馈入口会提示未配置）。

### 截图与软著材料（文档产物）

```bash
flutter test tool/screenshot/capture_screens_test.dart --update-goldens  # 离屏渲染 5 张 1080×1920 界面截图
python tool/optimize_screenshots.py                                     # 去 Alpha / 重压缩为商店可用（均 < 1M）
python tool/make_copyright_materials.py                                 # 生成软著程序鉴别材料(60页)与文档鉴别材料(17页)
python tool/gen_sound_packs.py                                          # 重新合成 3 套 × 13 场景原创音效 WAV
```

- 截图：`docs/store/screenshots/`（设置页 / 看词页 / 投票页 / 音效与关于 / 结算页）；`tool/screenshot/` 下的测试默认不随 `flutter test` 执行。
- 软著：`docs/copyright/程序鉴别材料_谁是卧底助手_V1.0.pdf`、`docs/copyright/文档鉴别材料_谁是卧底助手_V1.0.pdf`（生成脚本 `tool/make_copyright_materials.py`，纯标准库 + 本机 Chrome 无头打印）。
- 隐私政策页：`docs/store/privacy-policy.html`（源文件），已发布到 GitHub Pages：https://bigbug4.github.io/who-is-the-spy/privacy-policy.html （入口 https://bigbug4.github.io/who-is-the-spy/ ，托管于 `gh-pages` 分支）。

---

## 5.1 iOS / iPhone 版本

项目自带完整 iOS 工程（`ios/Runner.xcodeproj`），已为 iPhone 完成适配：

- Bundle ID 与 Android 一致：`com.mistydissipate.uncoveragent`；最低 iOS 13.0（`ios/Podfile` 同步锁定）
- iPhone 竖屏锁定、iPad 四向（与 `main.dart` 方向策略一致）；启动屏深色底 `#0B1020`
- `Info.plist`：`LSApplicationQueriesSchemes`（mailto/https/http，修复反馈邮件在 iOS 失效）、`UIUserInterfaceStyle = Dark`、`ITSAppUsesNonExemptEncryption = false`、`CFBundleLocalizations = [zh-Hans, en]`
- 修复 `file_selector_ios` 必须提供 UTI 的问题（`audioFileTypeGroup` 带 `uniformTypeIdentifiers`），iPhone 上自定义替换音效可用
- 6 个插件均有 iOS 实现：audioplayers_darwin / file_selector_ios / path_provider_foundation / shared_preferences_foundation / url_launcher_ios / package_info_plus

**构建需要 macOS + Xcode**（Windows 无法编译 iOS）：

```bash
flutter pub get
cd ios && pod install && cd ..
open ios/Runner.xcworkspace      # 选 Signing Team 后真机运行
flutter build ipa --release --dart-define=GITHUB_REPO=Bigbug4/who-is-the-spy
```

没有 Mac 时可用仓库自带工作流 `.github/workflows/ios-unsigned.yml`（Actions 手动触发或推送 `v*` tag）产出**未签名** `Runner-unsigned.ipa`（已在 macOS runner 实测编译通过），再用 Sideloadly / AltStore 以个人 Apple ID 重签安装。完整步骤、差异与真机回归清单见 `docs/06-iOS适配与构建指南.md`。

**上架与登记材料**：`docs/07-应用商店上架信息.md`（应用身份 / 平台填写总览）、`docs/store/OPPO软件商店上架材料.md`（OPPO 展示信息 / 权限说明 / 资质信息 / 隐私政策页）、`docs/store/screenshots/`（5 张 1080×1920 竖版截图）、`docs/copyright/软著登记填写文案.md` 与两份已生成的软著鉴别材料 PDF；证书指纹、keystore 路径、反馈邮箱等敏感信息不入库，需在本机获取。

---

## 6. 已知事项与后续

- 未做真机自动化测试，需在真机（一加 Ace 2 / Android 16）上手工回归一遍新界面、音效与振动。
- iOS 编译已通过 GitHub Actions 的 macOS runner 验证（未签名 IPA 13.4MB）；签名安装与真机交互待 iPhone 实测，清单见 `docs/06-iOS适配与构建指南.md`。
- 反馈邮件依赖设备已安装邮箱客户端（`mailto` 已在 Manifest `<queries>` 中声明）。
- 「前往发布页」直接打开 GitHub Release 页面，未接入应用内版本比较（`UpdateService.checkForUpdates` 已实现，可按需接入）。
- `android/gradle.properties` 已加 `kotlin.incremental=false`：Windows 下 pub cache（C:）与工程（D:）跨盘符时，Kotlin 增量编译会报 `this and base files have different roots` 导致插件模块编译失败。
- 可选后续迭代：战绩统计、自定义角色、在线词库、CI 构建。
