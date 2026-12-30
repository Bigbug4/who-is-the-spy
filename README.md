# 谁是卧底助手（Uncover Agent）

**版本**：v1.1.0（pubspec `1.1.0+2`；分 abi 打包后 arm64 包 versionCode 显示为 2002 = 2000 + arm64 偏移 2）
**最后更新**：2026-12-30
**状态**：可用（Android，Flutter 3.41.9 锁定）

---

## 1. 项目简介

线下聚会用的「谁是卧底」桌游主持助手：

- 4–12 人开局，支持卧底数配置、**白板卧底**、**随机看词顺序**、**玩家昵称**
- 逐人翻牌看词（3D 翻牌动画 + 防偷看）
- 计票式投票：**平票自动进入重投**、淘汰公布身份、发言计时、投票记录、按住回看词汇
- 结算页展示胜负、本局词对、全员身份与每轮票数，一键再来一局
- 9 个官方主题词库（511 组词对）+ 用户词库（新建 / 编辑 / 导出 TOML）
- **智能导入**：把 AI（豆包、元宝等）生成的词库文本直接粘贴，自动识别成词对；内置可一键复制的 AI 提示词
- 深色霓虹视觉 + 动效 + 内置音效（本地合成 WAV，离线可用）

---

## 2. 目录结构

```text
lib/
├── main.dart                     # 入口：主题、竖屏策略、音效初始化
├── models/
│   └── game_models.dart          # GameRole(平民/卧底/白板)、Player、GameSetup、VoteOutcome、VoteRoundRecord
├── screens/
│   ├── setup_screen.dart         # 设置页（人数/卧底/白板/开关/词库/昵称）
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
│   ├── sound_service.dart        # 音效与触感反馈
│   ├── issue_report_service.dart # 邮件反馈日志
│   └── update_service.dart       # 发布页跳转 / 更新检查
├── theme/app_theme.dart          # 配色、主题、渐变
├── utils/
│   ├── app_logger.dart
│   └── page_transitions.dart     # 页面转场 / 渐显动画
└── widgets/common/               # AppBackground / GlassCard / GradientButton / ScaleTap
assets/
├── wordbanks/                    # 9 个 TOML 词库 + index.json
├── sounds/                       # 10 个本地合成 WAV 音效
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

## 4. 环境与依赖

| 组件 | 版本 / 路径 | 说明 |
|---|---|---|
| Flutter | **3.41.9**（Dart 3.11.5） | `D:\Android\flutter-3.41.9\flutter`，已锁定 |
| Android SDK | `D:\Android\Sdk`（Platform 36 / 35 / 34，build-tools 36.0.0） | `ANDROID_HOME` / `ANDROID_SDK_ROOT`；Platform 35 为 `audioplayers_android` 所需 |
| JDK | 21（`D:\Android\jdk\jdk-21.0.13.1+2`） | 通过 `flutter config --jdk-dir` 指定，不改全局 JAVA_HOME |
| Gradle / AGP / Kotlin | 8.14 / 8.11.1 / 2.2.20 | 已在 `gradle-wrapper.properties`、`settings.gradle.kts` 固定 |
| NDK / CMake | 28.2.13676358 / 3.22.1 | 首次构建自动安装 |
| 包名 | `com.mistydissipate.uncoveragent` | 发布签名使用专用 keystore |

主要依赖：`audioplayers 6.7.1`（锁定，6.8+ 需 Flutter 3.44+）、`shared_preferences`、`url_launcher`、`package_info_plus`、`http`。**已移除 `google_fonts`，全部使用系统字体，无运行时联网下载字体。**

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
flutter test                    # 35 个用例全部通过
```

### 构建真机 arm64 release 包

```bash
flutter build apk --release --target-platform android-arm64 --split-per-abi \
  --dart-define=GITHUB_REPO=MistyDissipate/who-is-the-undercover
```

产物：`build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`（只保留此包）。安装：

```bash
adb install -r build\app\outputs\flutter-apk\app-arm64-v8a-release.apk
```

### 签名

- keystore：`D:\Android\keystore\uncover-release.jks`（别名 `uncover`，PKCS12，RSA 2048，有效期 10000 天）
- 配置文件：`android/key.properties`（已在 `.gitignore` 中忽略，**不要提交到版本库**）
- 备份好 keystore 与密码，后续升级必须使用同一签名。

---

## 6. 已知事项与后续

- 未做真机自动化测试，需在真机（一加 Ace 2 / Android 16）上手工回归一遍新界面、音效与振动。
- 反馈邮件依赖设备已安装邮箱客户端（`mailto` 已在 Manifest `<queries>` 中声明）。
- 「前往发布页」直接打开 GitHub Release 页面，未接入应用内版本比较（`UpdateService.checkForUpdates` 已实现，可按需接入）。
- 首次 release 构建若出现 Kotlin 守护进程报 `Could not close incremental caches in build\audioplayers_android\kotlin`，Gradle 会自动回退为进程内编译并成功；如复现可在 `android/gradle.properties` 加 `kotlin.compiler.execution.strategy=in-process` 或清理该目录后重试。
- 可选后续迭代：战绩统计、自定义角色、在线词库、CI 构建。
