# OPPO 软件商店上架材料 · AI 复用上下文（谁是卧底助手）

> **这是什么**：一份自包含的「交接记忆」，用来在其他会话或新项目里，让 AI 不用翻聊天记录就能快速重建「谁是卧底助手」Android 版的 OPPO 软件商店上架材料（商店展示信息 / 权限说明 / 资质信息）。
> **对应项目**：谁是卧底助手（Flutter 跨平台，Android + iOS）；本文件对应 Android 产品版本 **v1.2.0**。
> **整理日期**：2026-12-30
> **正式产物**（冲突时以它们为准）：`docs/store/OPPO软件商店上架材料.md`、`docs/store/ic_launcher_512.png`、`docs/store/screenshots/`（5 张 1080×1920 截图）、`docs/store/privacy-policy.html`（已部署：https://bigbug4.github.io/who-is-the-spy/privacy-policy.html）。

---

## 0. 直接丢给新 AI 的提示词

```text
请按以下「OPPO 软件商店上架材料 · AI 复用上下文」为「谁是卧底助手」（Android 版）生成 / 更新 OPPO 软件商店上架材料：
1）按 OPPO 开放平台三页输出：软件商店展示信息（图标规格 + 一句话简介 + 应用介绍 + 版本说明 + 竖版截图清单）、权限说明、资质信息；
2）给出可直接粘贴的文案，以及需上传素材的规格和本地路径；
3）按「上架前检查清单」逐项自查，并列出必须由用户本人办理的事项。
事实基线：versionName 1.2.0 / versionCode 2003；包名 com.mistydissipate.uncoveragent；发布 APK 仅申请 INTERNET 一个系统权限；仅 arm64-v8a；竖屏；minSdk 24 / targetSdk 36；应用名「谁是卧底助手」。
隐私红线：不把证书指纹、keystore 路径、反馈邮箱写入仓库或文档；未部署的 URL 不要写成已上线。
若某些事实（证书指纹、截图、资质证书、隐私政策公网地址）未在材料中提供，请标明缺口，不要编造。
```

---

## 1. 应用身份与版本事实（v1.2.0，已核对）

| 项目 | 取值 |
|---|---|
| 应用名称 | `谁是卧底助手` |
| 包名（applicationId） | `com.mistydissipate.uncoveragent` |
| versionName / versionCode | `1.2.0` / `2003`（v1.1.0 为 `1.1.0` / `2002`，versionCode 须单调递增） |
| minSdk / targetSdk / compileSdk | `24` / `36` / `36`（运行要求 Android 7.0 及以上） |
| 发布 ABI | 仅 `arm64-v8a` |
| 屏幕方向 | 固定竖屏 |
| APK 文件 | `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` |
| APK 大小 | `20,240,652` 字节（约 19.3 MiB） |
| 签名证书 | 项目专用发布证书；证书指纹与 DN 在本机用 `apksigner verify --print-certs <apk>` 查看，**不写入仓库** |
| 技术栈 | Flutter 3.41.9 / Dart 3.11.5；Android Gradle 8.14 / AGP 8.11.1 / Kotlin 2.2.20 / JDK 17 |
| 第三方 SDK | 无广告、无统计、无推送 SDK |
| 数据与隐私 | 离线可玩；无账号体系；设置/词库/自定义音效仅存本机；仅「检查更新」按需访问 GitHub Releases 公开接口 |

> 发新版时必须重新取值：`pubspec.yaml` 的 version、APK 构建产物的大小、versionCode（Flutter 分 abi 机制：2000 + build 号）、minSdk/targetSdk，并重新打包后再上传。不要沿用上表旧版本数据。

---

## 2. 软件商店展示信息（可直接复制）

### 2.1 应用图标
- 文件：`docs/store/ic_launcher_512.png`
- 规格：**512×512 px、PNG、8 位 RGB（无 Alpha 通道）、直角、不透明底、358,439 字节（< 1M）**
- 来源：由应用图标 `ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png` 2×2 均值缩放（主色深蓝底 + 品牌图形），与应用内图标同源，满足 OPPO「直角上传、不得切圆角、不可透明底」要求。

### 2.2 一句话简介（8 个字符，无标点与空格）
```text
谁是卧底发词助手
```
备选（12 个字符）：`谁是卧底聚会发词计票助手`

### 2.3 应用介绍（不含 HTML 标签，可直接粘贴）
```text
谁是卧底助手是一款为线下聚会与团建准备的「谁是卧底」游戏主持辅助工具，装在一台手机上即可完成整局游戏：支持 3 至 12 人，可设置卧底与白板、随机看词顺序与玩家昵称；逐人翻牌看词，避免传看手机时偷看；投票页自动计票并在平票时进入重投，支持发言计时、投票记录与忘词回看；结算页展示胜负、本局词对与全员身份。内置日常、美食、职场、运动、脑洞等 9 个主题词库共 511 组词对，支持自建与导入导出词库，并可粘贴 AI 生成的词库文本自动解析入库。应用还提供经典整活、街机 8-bit、戏精大片 3 套原创搞笑音效包，覆盖翻牌、淘汰、平票与结算等 13 个场景，支持一键静音与自定义替换。全程离线可玩，无需登录，无广告、无内购，不收集个人信息。
```

### 2.4 版本说明（v1.2.0）
```text
本次上架版本为 v1.2.0：1、全新深色霓虹界面与动效，支持 3 至 12 人开局、卧底与白板配置、逐人翻牌看词、投票计票、平票重投、发言计时与结算；2、内置 9 个主题词库（511 组词对），新增智能词库导入，支持粘贴 AI 生成文本自动解析，支持自建词库与 TOML 导入导出；3、新增 3 套搞笑音效包（经典整活 / 街机 8-bit / 戏精大片）覆盖 13 个场景，支持一键静音与单场景自定义替换；4、新增首页版本信息与「音效与关于」页，支持检查更新与问题反馈。
```

### 2.5 应用竖版截图（5 张，**已生成**）
- 规格：**1080×1920 px、PNG、每张 < 1M**；纯应用界面截图，无手机边框与宣传图。
- 文件：`docs/store/screenshots/01_设置页.png`（842 KB）、`02_看词页.png`（776 KB）、`03_投票页.png`（173 KB，256 色）、`04_音效与关于.png`（932 KB）、`05_结算页.png`（848 KB）。
- 生成：`flutter test tool/screenshot/capture_screens_test.dart --update-goldens`（离屏渲染 v1.2.0 真实界面，1080×1920/DPR 3.0）→ `python tool/optimize_screenshots.py`（去 Alpha 重压缩，超 1M 自动 256 色量化）。无系统状态栏、无第三方通知图标。
- 真机补拍（可选）：`adb install -r build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`；`adb shell wm size 1080x1920`；`adb exec-out screencap -p > 01_setup.png`；截完 `adb shell wm size reset`。
- 横版截图：固定竖屏，无横版界面，可不上传。

---

## 3. 权限说明（APK 实际仅申请 INTERNET）

| 权限 | 类型 | 应用是否实际申请 | 表单处理方式 |
|---|---|---|---|
| `android.permission.BIND_DEVICE_ADMIN`（激活设备管理器组件） | 系统危险权限 | **否** | 三项均选「未使用该权限」，无需上传说明图 |
| `android.permission.INTERNET`（拥有完全的网络访问权限） | 普通权限 | **是** | 按下方文案填写用途 |
| `com.mistydissipate.uncoveragent.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` | 应用自定义签名级权限（AndroidX 自动生成） | 系统组件内部使用 | 非系统权限、不向用户申请授权，无需填报 |

**未申请任何危险权限**：无存储、相机、麦克风、定位、通讯录、电话、短信、悬浮窗、设备管理器权限；选择本地音频使用系统文件选择器。

- **INTERNET 使用目的**：低频 / 按需使用。
- **具体功能**：检查更新（读取最新版本信息 / 打开版本发布页）。
- **功能补充说明（可直接粘贴）**：
```text
该权限仅用于应用内「检查更新」功能：仅在用户主动点击检查更新时，向 GitHub Releases 公共接口发起 HTTPS 请求读取最新版本号；用户点击「前往发布页」时由系统浏览器打开版本发布页。应用不会自动发起其他网络请求，不上传任何游戏数据与个人信息，不含广告、统计或推送 SDK；问题反馈由用户在系统邮件客户端中确认后自行发送。
```

> 核查命令示例：`D:/Android/Sdk/build-tools/<版本>/aapt2.exe dump permissions <apk>`；务必看合并后的签名 APK。

---

## 4. 资质信息逐项

| 表单项 | 是否必填 | 本应用处理与建议 |
|---|---|---|
| 特殊资质评估 | 必填 | 点击「评估所需资质」，按实际功能勾选「工具类 / 休闲娱乐、无账号与 UGC、无付费交易」；按评估结果决定后续材料 |
| 软件著作权归属权 | 必填 | 选「**自研**」 |
| 软件版权证书 | 必填 | 选「**电子版**」上传软著登记证书 PDF（< 20M）。未取得证书时须先按 `docs/copyright/软著登记填写文案.md` 完成软著登记；登记材料不能代替证书上传 |
| 免责承诺函 | 选填（建议提交） | 下载 OPPO 模板，按「线下聚会辅助工具、不收集个人信息、无付费与赌博功能」如实填写签字/盖章上传（JPG/PNG < 1M） |
| 隐私政策网址 | **必填** | **已部署**：`https://bigbug4.github.io/who-is-the-spy/privacy-policy.html`（GitHub Pages `gh-pages` 分支，已验证 HTTP 200）；入口页 `https://bigbug4.github.io/who-is-the-spy/` |
| 特殊行业资质 | 视评估结果 | 不含需前置许可行业；评估未要求则留空 |
| 上传特殊资质证书压缩包 | 视评估结果 | 无要求则不传；支持 JPG/PNG 或 zip（< 100M） |
| 安全评估报告 | 视评估结果 | 无账号 / 无社交社区 / 无公众言论发布，通常不触发 |
| 评估报告通过截图 | 视评估结果 | 仅在上一步需要并提交时上传（JPG/PNG < 1M） |

### 隐私政策页
- 本地源文件：`docs/store/privacy-policy.html`（纯静态中文 UTF-8 HTML，无外链脚本、无需登录；更新日期 2026 年 12 月 30 日）。
- 公网地址：**https://bigbug4.github.io/who-is-the-spy/privacy-policy.html**（已部署，HTTP 200 已验证；入口页 `https://bigbug4.github.io/who-is-the-spy/`）。托管方式：仓库 `gh-pages` 分支根目录（`privacy-policy.html` + `index.html` + `.nojekyll`），GitHub Pages legacy 构建；改内容后需同步更新 `gh-pages` 分支。
- 内容边界：不收集个人信息、无广告/统计/推送；设置/词库/音效仅本机；仅检查更新访问 GitHub Releases API；反馈走系统邮件客户端。
- 格式要求：公开 HTTPS 直出静态 HTML，不能是 PDF、Word、图片、网盘分享页或需点击跳转的页面。

### 必须由用户本人办理的事项
1. 软著登记与证书上传（见 `docs/copyright/软著登记填写文案.md`；两份鉴别材料 PDF 已生成：程序 60 页、文档 17 页）。
2. ~~部署隐私政策页~~：已完成（URL 见上）。
3. ~~补拍 1080×1920 竖版截图~~：已生成 5 张（`docs/store/screenshots/`）。
4. 免责承诺函签字/盖章上传。
5. 特殊资质评估。
6. 签名指纹如平台要求：本机执行 `apksigner verify --print-certs <apk>` 获取，不写入仓库。

---

## 5. 合规文案红线

**一句话定位**：这是一款线下聚会用的「谁是卧底」游戏主持辅助工具，全程离线可玩，无账号、无广告、无内购、无真金白银交易。

- 不写「博彩 / 下注 / 抽奖 / 真金白银」等表述；不宣称能预测、改运或替代医疗/法律/投资建议。
- 有检查更新网络请求，不写「绝对零联网 / 永不联网」；统一写「离线可玩，仅检查更新按需联网」。
- 不写「绝对隐私」等绝对化用语；按隐私政策如实说明。
- 应用名、APK `application-label`、商店名称、README、隐私政策标题统一为「谁是卧底助手」。

---

## 6. 上架前检查清单

- [ ] 应用名 / 包名 / versionName 1.2.0 / versionCode 2003 与表单、版本说明一致
- [ ] 图标 512×512、PNG RGB 无透明通道、直角、< 1M（`docs/store/ic_launcher_512.png` 已备）
- [x] 竖版截图 5 张、1080×1920、每张 < 1M、纯界面（`docs/store/screenshots/`，已生成）
- [ ] 权限表单：仅 INTERNET；`BIND_DEVICE_ADMIN` 三项均「未使用」
- [ ] INTERNET 补充说明已填（仅检查更新按需使用）
- [x] 隐私政策 URL 公网 200、内容与 App 内一致（`https://bigbug4.github.io/who-is-the-spy/privacy-policy.html`，已验证）
- [ ] 软著电子证书 PDF < 20M、权利人与申请主体一致（待登记）
- [ ] 免责承诺函已签字/盖章
- [ ] 特殊资质评估已完成
- [ ] 一句话简介无标点空格（8 字）
- [ ] 应用介绍 / 版本说明无违规表述
- [ ] 构建时已注入 `--dart-define=SUPPORT_EMAIL=<反馈邮箱>` 与 `--dart-define=GITHUB_REPO=Bigbug4/who-is-the-spy`

---

## 7. 发布新版本时要更新的数据

| 项目 | 更新方式 |
|---|---|
| versionName / versionCode | `pubspec.yaml` 的 version 递增（`1.2.0+3` → 下一个 build 号），分 abi 机制 arm64 versionCode = 2000 + build 号 |
| APK 大小 | 重新构建后 `ls -l` / `stat` 获取并替换；签名用同一 keystore |
| 版本说明 | 按本版实际更新重写，突出用户可感知变化，避免违规词 |
| 竖版截图 | 界面/文案有改动就重截受影响页面；保持 1080×1920、< 1M |
| 隐私政策 | 隐私行为变化时更新 `docs/store/privacy-policy.html` 并重新部署验证 200 |
| 软著证书 | 登记新版本后上传最新证书并确认名称对应关系 |

---

## 8. 常见坑与修复

| 现象 | 原因 | 修复 |
|---|---|---|
| 图标被拒 | 带圆角/透明角、不透明底不符 | 用 `docs/store/ic_launcher_512.png`（RGB、直角、不透明） |
| 权限表单误选设备管理器 | `BIND_DEVICE_ADMIN` 为平台预置抽检条目，APK 未申请 | 三项均选「未使用」 |
| 截图被拒 | 状态栏有通知图标/边框/尺寸不符/超过 1M | 重截；`wm size 1080x1920` 后截再 reset |
| 隐私政策 URL 审核不通过 | URL 打不开、需登录、跳转、是 PDF/图片/网盘页 | 部署静态 HTML 到公开 HTTPS，无痕验证 200 |
| 被指虚假宣传 | 写了「永不联网 / 绝对隐私」 | 改为「离线可玩，仅检查更新按需联网」并按隐私政策说明 |
| 软著名称与商店名不一致 | 软著全称与展示名不同 | 尽量统一「谁是卧底助手」；若用备选「谁是卧底助手软件」一并说明对应关系 |
| 反馈入口不可用 | 构建时未注入 SUPPORT_EMAIL（默认空） | 重新构建加 `--dart-define=SUPPORT_EMAIL=<反馈邮箱>` |

---

## 9. 文件索引（仓库内）

| 路径 | 作用 |
|---|---|
| `docs/store/OPPO软件商店上架材料.md` | 正式逐项上架材料（可直接复制） |
| `docs/store/OPPO上架材料_AI复用上下文.md` | 本文件（记忆包） |
| `docs/store/ic_launcher_512.png` | 512×512 直角不透明商店图标 |
| `docs/store/privacy-policy.html` | 隐私政策静态页（已部署：https://bigbug4.github.io/who-is-the-spy/privacy-policy.html） |
| `docs/store/screenshots/` | 5 张 1080×1920 竖版截图（已生成） |
| `docs/copyright/软著登记填写文案.md` | 软著登记填写文案（上架证书来源） |
| `docs/copyright/软著登记材料_AI复用上下文.md` | 软著侧 AI 复用记忆包 |
| `docs/07-应用商店上架信息.md` | 汇总说明（应用身份 / 平台填写 / 清单） |
