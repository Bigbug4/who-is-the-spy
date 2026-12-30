# -*- coding: utf-8 -*-
"""生成软件著作权登记用的两份鉴别材料 PDF（无第三方依赖：HTML 排版 + Chrome 无头打印）。

用法：
    python tool/make_copyright_materials.py            # 生成程序鉴别材料 + 文档鉴别材料
    python tool/make_copyright_materials.py program    # 仅生成程序鉴别材料
    python tool/make_copyright_materials.py manual     # 仅生成文档鉴别材料

产物（docs/copyright/）：
    - 程序鉴别材料_谁是卧底助手_V1.0.pdf  A4×60 页，每页 50 行源码，前 30 页 + 后 30 页
    - 文档鉴别材料_谁是卧底助手_V1.0.pdf  用户操作手册（封面 + 目录 + 正文，含 5 张界面截图）

实现要点：
    * 程序材料：源码按「lib/**/*.dart + android/**/kotlin/**/*.kt」稳定排序收集、去掉纯空行，
      按 50 行/页折算；取前 30 页与后 30 页。每页用固定高度的 .page 容器，源码行在 Python 侧按
      字宽预折行（避免依赖浏览器换行），页眉「谁是卧底助手 V1.0 源程序」，页脚「第 X 页 共 60 页」。
    * 文档材料：正文块用同一套 CSS 在隐藏版式页中由浏览器完成测量（Chrome --dump-dom 取回每块高度），
      再用简单的分页器把内容块分配到固定 A4 页里，因此目录页码、页眉页脚都准确可控。
"""

from __future__ import annotations

import html
import json
import math
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "docs" / "copyright"
SHOT_DIR = ROOT / "docs" / "store" / "screenshots"
SRC_DIR = ROOT / "tool" / "screenshots_src"

SOFTWARE_NAME = "谁是卧底助手"
SOFTWARE_VERSION = "V1.0"
PRODUCT_VERSION = "1.2.0"
BUILD_DATE = "2026 年 12 月"

PROGRAM_PDF = OUT_DIR / f"程序鉴别材料_{SOFTWARE_NAME}_{SOFTWARE_VERSION}.pdf"
MANUAL_PDF = OUT_DIR / f"文档鉴别材料_{SOFTWARE_NAME}_{SOFTWARE_VERSION}.pdf"

LINES_PER_PAGE = 50
HEAD_PAGES = 30
TAIL_PAGES = 30

CHROME_CANDIDATES = [
    r"C:\Program Files\Google\Chrome\Application\chrome.exe",
    r"C:\Program Files (x86)\Google\Chrome\Application\chrome.exe",
    r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
    r"C:\Program Files\Microsoft\Edge\Application\msedge.exe",
]


# ---------------------------------------------------------------------------
# 通用：调用 Chrome 无头模式
# ---------------------------------------------------------------------------
def find_chrome() -> str:
    for path in CHROME_CANDIDATES:
        if Path(path).exists():
            return path
    raise RuntimeError("未找到 Chrome / Edge 浏览器，无法导出 PDF")


def _run_chrome(args: list[str], timeout: int = 180) -> subprocess.CompletedProcess:
    chrome = find_chrome()
    profile = tempfile.mkdtemp(prefix="uncover_copyright_chrome_")
    base = [
        chrome,
        "--headless=new",
        "--disable-gpu",
        "--no-sandbox",
        "--hide-scrollbars",
        f"--user-data-dir={profile}",
        "--allow-file-access-from-files",
    ]
    try:
        return subprocess.run(
            base + args,
            capture_output=True,
            timeout=timeout,
        )
    finally:
        # Chrome 退出后再清理临时配置目录，失败不影响主流程
        for _ in range(5):
            try:
                shutil.rmtree(profile)
                break
            except OSError:
                time.sleep(0.3)


def html_to_pdf(html_path: Path, pdf_path: Path) -> int:
    """用 Chrome --print-to-pdf 导出 PDF，返回页数。"""
    if pdf_path.exists():
        pdf_path.unlink()
    proc = _run_chrome(["--no-pdf-header-footer", f"--print-to-pdf={pdf_path}", html_path.resolve().as_uri()])
    if not pdf_path.exists():
        raise RuntimeError(f"Chrome 未生成 PDF：{pdf_path}\n{proc.stderr.decode('utf-8', 'ignore')[-800:]}")
    data = pdf_path.read_bytes()
    return len(re.findall(rb"/Type\s*/Page[^s]", data))


def measure_heights(html_path: Path) -> dict[str, float]:
    """在隐藏测量页中执行 JS（把每个 .blk 的高度写入 <pre id="measurements">），用 --dump-dom 取回。"""
    proc = _run_chrome(["--dump-dom", "--virtual-time-budget=8000", html_path.resolve().as_uri()])
    dom = proc.stdout.decode("utf-8", "ignore")
    marker = '<pre id="measurements">'
    start = dom.find(marker)
    if start < 0:
        raise RuntimeError("测量页未返回高度数据：" + dom[:500])
    start += len(marker)
    end = dom.find("</pre>", start)
    return json.loads(html.unescape(dom[start:end]))


def write_html(path: Path, title: str, css: str, body: str) -> None:
    content = (
        "<!doctype html>\n<html lang=\"zh-CN\"><head><meta charset=\"utf-8\">"
        f"<title>{html.escape(title)}</title><style>{css}</style></head>\n"
        f"<body>{body}</body></html>\n"
    )
    path.write_text(content, encoding="utf-8")


BASE_CSS = """
@page { size: A4; margin: 0; }
* { box-sizing: border-box; }
html, body { margin: 0; padding: 0; background: #fff; }
.page {
  position: relative; width: 210mm; height: 297mm; overflow: hidden;
  page-break-after: always; break-after: page; background: #fff;
  -webkit-print-color-adjust: exact; print-color-adjust: exact;
}
.page:last-child { page-break-after: auto; break-after: auto; }
"""


# ---------------------------------------------------------------------------
# 一、程序鉴别材料
# ---------------------------------------------------------------------------
def collect_source() -> tuple[list[str], dict]:
    """收集双端核心源码（去纯空行），按稳定顺序排列。口径与软著填写文案一致。"""
    dart_files = sorted((ROOT / "lib").rglob("*.dart"), key=lambda p: p.as_posix().lower())
    kotlin_files = sorted((ROOT / "android" / "app" / "src" / "main" / "kotlin").rglob("*.kt"), key=lambda p: p.as_posix().lower())
    files = dart_files + kotlin_files
    lines: list[str] = []
    raw_lines = 0
    for path in files:
        text = path.read_text(encoding="utf-8", errors="replace")
        for raw in text.splitlines():
            raw_lines += 1
            line = raw.replace("\t", "    ").rstrip()
            if line.strip():
                lines.append(line)
    stats = {
        "files": len(files),
        "dart_files": len(dart_files),
        "kotlin_files": len(kotlin_files),
        "raw_lines": raw_lines,
        "code_lines": len(lines),
        "total_pages": math.ceil(len(lines) / LINES_PER_PAGE),
    }
    return lines, stats


def _char_em(ch: str) -> float:
    """估算字符宽度（单位 em）：Consolas 西文约 0.55em，中文回退到雅黑约 1.0em。"""
    o = ord(ch)
    if o < 128:
        return 0.56
    if o > 0xFFFF:  # emoji 等
        return 1.25
    return 1.02


def wrap_source_line(text: str, cap_em: float, cont_cap_em: float) -> list[str]:
    """按估算字宽把一行源码拆成若干可视行（不增删字符）。续行额外缩进，容量相应减小。"""
    if not text:
        return [""]
    if sum(_char_em(c) for c in text) <= cap_em:
        return [text]
    chunks: list[str] = []
    cur: list[str] = []
    w = 0.0
    limit = cap_em
    for ch in text:
        cw = _char_em(ch)
        if cur and w + cw > limit:
            chunks.append("".join(cur))
            cur, w = [], 0.0
            limit = cont_cap_em
        cur.append(ch)
        w += cw
    if cur:
        chunks.append("".join(cur))
    return chunks


def generate_program_pdf(out_path: Path) -> dict:
    lines, stats = collect_source()
    total_pages = stats["total_pages"]
    if total_pages <= HEAD_PAGES + TAIL_PAGES:
        selected = list(range(total_pages))
    else:
        selected = list(range(HEAD_PAGES)) + list(range(total_pages - TAIL_PAGES, total_pages))

    # 版面参数（mm）：左右边距 18，页眉线在 16，代码区 21~283，页脚 287
    margin_lr = 18.0
    code_top = 21.0
    code_bottom = 282.0
    code_height = code_bottom - code_top
    content_w_pt = (210.0 - margin_lr * 2) / 25.4 * 72.0
    font_pt = 7.2
    cap_em = content_w_pt / font_pt * 0.985  # 留 1.5% 余量，避免估算误差导致横向溢出
    cont_cap_em = cap_em * 0.955  # 续行缩进 6mm 后可用宽度变窄

    pages_html: list[str] = []
    page_row_counts: list[int] = []
    total_out = len(selected)
    for out_idx, src_page in enumerate(selected):
        page_no = out_idx + 1
        rows: list[tuple[str, bool]] = []  # (文字, 是否为源码行首行)
        for line in lines[src_page * LINES_PER_PAGE:(src_page + 1) * LINES_PER_PAGE]:
            chunks = wrap_source_line(line, cap_em, cont_cap_em)
            for k, chunk in enumerate(chunks):
                rows.append((chunk, k == 0))
        row_h = min(5.16, code_height / max(len(rows), 1))
        page_row_counts.append(len(rows))
        row_divs = []
        for text, is_first in rows:
            cls = "row" if is_first else "row cont"
            row_divs.append(f'<div class="{cls}">{html.escape(text)}</div>')
        pages_html.append(
            f'<section class="page">'
            f'<div class="hd"><span>{SOFTWARE_NAME} {SOFTWARE_VERSION} 源程序</span><span></span></div>'
            f'<div class="code" style="top:{code_top}mm;height:{code_height}mm;--rowh:{row_h:.3f}mm">'
            + "".join(row_divs)
            + "</div>"
            f'<div class="ft">第 {page_no} 页 共 {total_out} 页</div>'
            "</section>"
        )

    css = BASE_CSS + f"""
.hd {{
  position: absolute; left: {margin_lr}mm; right: {margin_lr}mm; top: 9mm; height: 5mm;
  display: flex; justify-content: space-between; align-items: center;
  font-family: "Microsoft YaHei", "SimSun", sans-serif; font-size: 8pt; color: #444;
  border-bottom: 0.5pt solid #999; padding-bottom: 1.2mm;
}}
.code {{ position: absolute; left: {margin_lr}mm; width: {210 - margin_lr * 2}mm; overflow: hidden; }}
.row {{
  height: var(--rowh); line-height: var(--rowh); white-space: pre; overflow: hidden;
  font-family: Consolas, "Microsoft YaHei", "SimSun", monospace; font-size: {font_pt}pt; color: #111;
}}
.row.cont {{ color: #333; padding-left: 6mm; }}
.ft {{
  position: absolute; left: 0; right: 0; bottom: 8mm; text-align: center;
  font-family: "Microsoft YaHei", "SimSun", sans-serif; font-size: 8.5pt; color: #333;
}}
"""
    work = ROOT / "build" / "copyright_tmp"
    work.mkdir(parents=True, exist_ok=True)
    html_path = work / "program.html"
    write_html(html_path, f"{SOFTWARE_NAME} {SOFTWARE_VERSION} 源程序", css, "\n".join(pages_html))
    pdf_pages = html_to_pdf(html_path, out_path)
    stats.update({
        "submitted_pages": total_out,
        "pdf_pages": pdf_pages,
        "max_rows_in_page": max(page_row_counts),
        "pages_with_wrap": sum(1 for n in page_row_counts if n > LINES_PER_PAGE),
        "pdf_bytes": out_path.stat().st_size,
    })
    return stats


# ---------------------------------------------------------------------------
# 二、文档鉴别材料（用户操作手册）
# ---------------------------------------------------------------------------
# 正文内容以块（block）描述：("h1", 标题) / ("h2", 标题) / ("p", 段落) / ("ul", [条目])
# / ("note", 提示) / ("img", 截图文件名, 图注) / ("table", 表头, 行列表, 列宽百分比)
MANUAL_BLOCKS: list[tuple] = [
    ("h1", "1 软件概述"),
    ("h2", "1.1 软件简介"),
    ("p", "谁是卧底助手（以下简称“本软件”）是一款面向线下聚会与团建的「谁是卧底」游戏主持辅助应用，支持 Android 与 iOS 手机。软件把发词、看词、计票与结算集中到一台手机上：组织者只需设置人数与身份，其余玩家依次传阅手机查看各自的词语，随后按轮投票淘汰，直至分出胜负。"),
    ("p", "本软件坚持「离线优先、最小权限、数据留在本机」的设计原则：主流程完全离线可用，无需注册账号，不收集个人信息，不含广告、内购、统计或推送组件；所有设置项、自建词库与自定义音效均保存在本机。"),
    ("h2", "1.2 主要特性"),
    ("ul", [
        "开局灵活：支持 3 至 12 人，可配置普通卧底人数与 1 名白板卧底，自动校验平民人数多于卧底阵营，并支持随机看词顺序、出局公布身份与自定义玩家昵称。",
        "逐人看词：按顺序逐人翻牌查看自己的词语，卡片采用 3D 翻转动画，看完须手动收起再传给下一位，避免误看与偷看。",
        "投票计票：按轮记录每位玩家得票，支持加票、减票与清空，自动判定最高票；平票时进入重投，内置发言倒计时，并提供投票记录与按住式忘词回看。",
        "结算清晰：按卧底是否全部出局判定平民或卧底胜利，展示本局词对、全员身份、每轮得票与出局情况，支持「再来一局」。",
        "词库丰富：内置 9 个主题词库共 511 组词对，支持自建、编辑、启用或停用、删除与 TOML 导入导出。",
        "智能导入：内置 AI 出题提示词模板，可将 AI 生成的词库文本整段粘贴，自动识别逐行词对、标签、表格、JSON、TOML 等格式，去重预览后一键入库。",
        "搞笑音效：3 套原创风格音效包（经典整活、街机 8-bit、戏精大片）覆盖 13 个界面与名场面音效，支持一键静音、试听、按场景替换为本地音频并持久化。",
        "版本与反馈：首页常驻版本号，「音效与关于」页展示版本、包名、引擎与素材声明，支持检查更新与邮件问题反馈。",
    ]),
    ("h2", "1.3 典型使用流程"),
    ("p", "设置人数与身份 → 选择词库 → 开始游戏 → 玩家逐人看词 → 第 1 轮投票与讨论（可用发言计时）→ 结算本轮投票（淘汰或平票重投）→ 重复投票直至卧底全部出局或卧底阵营达到人数优势 → 结算页查看词对与全员身份 → 再来一局或返回首页。"),

    ("h1", "2 运行环境与安装"),
    ("h2", "2.1 运行环境"),
    ("table", ["项目", "要求"], [
        ["Android", "Android 7.0（API 24）及以上，arm64-v8a 设备"],
        ["iOS", "iOS 13.0 及以上，iPhone 竖屏使用（iPad 支持横竖屏）"],
        ["存储空间", "约 30 MB 可用空间（应用本体约 20 MB，词库与音效随包内置）"],
        ["网络", "非必需。仅「检查更新」与「问题反馈」按需使用网络或系统邮件客户端"],
    ], [22, 78]),
    ("h2", "2.2 安装与启动"),
    ("p", "Android：获取发布页提供的安装包 app-arm64-v8a-release.apk，在文件管理器中点击安装包并按系统提示完成安装；如系统提示「未知来源应用」，请允许来自该来源的安装。iOS：通过 App Store、TestFlight 或经开发者签名安装后，在桌面点击「谁是卧底助手」图标启动。"),
    ("p", "启动后进入设置首页，顶部显示应用标识与名称，底部固定显示当前版本号，例如「谁是卧底助手 · v1.2.0（Build 3）」。"),
    ("h2", "2.3 数据存储与卸载"),
    ("p", "应用设置、自建词库、玩家昵称与自定义音效均保存在设备本机的应用私有目录（Android 为应用内部存储，iOS 为应用沙盒）。卸载应用会一并删除上述本机数据；当前版本不提供云同步，如需保留自建词库，可在卸载前导出 TOML 文本备份。"),

    ("h1", "3 首页与开局设置"),
    ("img", "01_设置页.png", "图 3-1 首页（开局设置）"),
    ("h2", "3.1 界面布局"),
    ("p", "首页自上而下依次为：标题栏（左侧应用标识与名称，右侧为「反馈问题」与「前往发布页」按钮）、标语区、玩家与卧底人数调节区、规则开关区（白板卧底、随机看词顺序、出局后公布身份）、词库选择区、玩家名单区、搞笑音效卡片，以及下方可滚动查看的其余设置；页面底部固定「开始游戏」按钮与版本号。"),
    ("h2", "3.2 玩家人数与身份"),
    ("p", "「玩家」一栏的范围为 3 至 12 人，点击两侧的减号与加号调节；「卧底」一栏的范围随玩家人数自动变化，用于设置普通卧底人数。下方实时显示本局身份构成，例如「本局身份：平民 4 人 · 卧底 1 人」。"),
    ("p", "打开「白板卧底」开关后，将额外加入 1 名没有词语的玩家，白板占用卧底阵营名额；软件会自动校正卧底人数与玩家人数，保证平民人数始终多于卧底阵营（普通卧底与白板之和）。"),
    ("h2", "3.3 规则开关"),
    ("ul", [
        "白板卧底：加入 1 名没有词的玩家，全靠演技蒙混过关。",
        "随机看词顺序：打乱传手机的顺序，避免靠站位猜身份。",
        "出局后公布身份：开启时淘汰弹窗会揭晓出局者是平民、卧底还是白板；关闭后只提示已淘汰，身份在结算页统一公布。",
    ]),
    ("h2", "3.4 词库与玩家昵称"),
    ("p", "「词库」区显示当前选中的词库及词对数量，并给出已启用词库数与总词对数；点击「管理词库」进入词库管理页（见第 8 章）。「玩家名单」区可为每位玩家编辑昵称（最多 8 个字），留空时使用默认昵称「玩家N」；也可点击「保存名单」记住本次名单，下次开局自动回填。"),
    ("h2", "3.5 搞笑音效与版本信息"),
    ("p", "「搞笑音效」卡片显示当前音效包与开关，点击右侧开关可一键静音或恢复，点击「音效设置」进入「音效与关于」页（见第 7 章）。页面底部固定显示「谁是卧底助手 · v1.2.0（Build 3）」，不随内容滚动而隐藏。"),
    ("p", "点击「开始游戏」后，软件从所选词库随机抽取一组词对并随机分配身份（白板不分配词），随后进入逐人看词页。"),

    ("h1", "4 逐人看词"),
    ("img", "02_看词页.png", "图 4-1 逐人看词（已翻开词卡）"),
    ("h2", "4.1 传阅与翻牌"),
    ("p", "看词页顶部显示当前进度（如「第 1 / 6 位」）与进度条，右上角喇叭按钮可随时静音。页面中部提示「请把手机交给 XXX」并显示大号姓名，避免传错人。"),
    ("p", "玩家确认周围无人偷看后，轻触卡片「点击查看我的词」，卡片以 3D 翻转动画翻到正面，展示「你的身份」与「你的秘密词」；看完点击「我记住了，下一位」收起卡片并交给下一位。末位玩家的按钮文案为「全员就绪，开始投票」，点击后进入投票页。"),
    ("h2", "4.2 白板与身份提示"),
    ("p", "平民与卧底看到的是同一词对中的不同词语，未翻开前界面完全一致，避免通过外观差异暴露身份。白板玩家翻开后提示「你没有词。听别人怎么描述，再巧妙地伪装成平民。」，其身份标签为「白板」。"),
    ("h2", "4.3 防误看设计"),
    ("p", "卡片未翻开时只显示背面提示，翻开后需手动点击「我记住了，下一位」才会轮到下一位；点击左上角关闭按钮可结束本局并返回设置页。"),

    ("h1", "5 投票与计票"),
    ("img", "03_投票页.png", "图 5-1 投票页（已计票）"),
    ("h2", "5.1 投票页布局"),
    ("p", "投票页顶部显示轮次标签（如「第 1 轮投票」）、存活与已出局人数，以及「投票记录」「发言计时」「忘词回看」和音效开关等按钮。下方为玩家卡片网格：每张卡片显示头像字、昵称与当前票数，已得票的卡片右侧显示减票按钮，未得票的显示加票按钮。"),
    ("h2", "5.2 加票、减票与清空"),
    ("p", "点击玩家卡片即为其加 1 票，点击卡片右侧的「+」加票、「−」减 1 票；底部的「清空」可一键清除本轮所有票数。所有改动即时生效并伴有轻触反馈与音效。"),
    ("h2", "5.3 结算、平票与淘汰"),
    ("p", "点击「结算本轮投票」后，软件按得票最高者判定淘汰：若最高票唯一，弹出淘汰弹窗并公布其身份（可在首页关闭「出局后公布身份」）。若多人并列最高票，则弹出「平票！进入重投」，点击「重新投票」进入下一轮；若没有任何票数，会提示「还没有票数，先点击玩家卡片计票」。"),
    ("p", "在淘汰弹窗点击「继续」后，若卧底阵营已全部出局（或存活卧底人数已达到胜利条件）则进入结算页，否则进入下一轮投票。每轮得票与结果都会写入「投票记录」，可随时查看。"),
    ("h2", "5.4 发言计时"),
    ("p", "点击「发言计时」打开计时面板，可选 30 / 60 / 90 / 120 秒四档（默认 60 秒）。点击「开始计时」后倒计时运行，支持暂停、继续、重置与重新选择时长；剩余最后 5 秒时播放滴答提示音，时间到以重音效与「时间到！」提示。"),
    ("h2", "5.5 忘词回看"),
    ("p", "点击「忘词回看」打开回看弹窗：按住某位玩家的按钮时，仅在按住期间显示该玩家的词语，松手即隐藏，防止旁边的人偷看；对白板玩家会提示「没有词，请听别人描述后伪装」。"),

    ("h1", "6 结算与再来一局"),
    ("img", "05_结算页.png", "图 6-1 平民胜利结算页"),
    ("h2", "6.1 胜负判定"),
    ("p", "当所有卧底（含白板）出局时，平民胜利；当存活卧底阵营人数不少于存活平民人数时，卧底阵营胜利。结算页顶部以奖杯或戏剧面具图标配合「平民胜利 / 卧底胜利」大标题、英文标识与一句点评展示结果。"),
    ("h2", "6.2 结算页信息"),
    ("p", "结算页包含三部分：本局词对卡片（平民词与卧底词）、全员身份揭晓（按编号列出每位玩家的身份、存活状态与词语，白板显示无词）、投票历史（每轮得票、平票或淘汰结果）。右上角喇叭按钮可一键静音或恢复结局音效。"),
    ("h2", "6.3 再来一局与返回首页"),
    ("p", "页面底部提供「返回首页」与「再来一局」两个按钮。「再来一局」沿用当前人数、身份与词库设置重新抽词发牌，直接进入看词页；「返回首页」回到设置页，可调整配置或更换词库。"),

    ("h1", "7 音效系统与音效设置"),
    ("img", "04_音效与关于.png", "图 7-1 「音效与关于」页"),
    ("h2", "7.1 三套风格音效包"),
    ("p", "本软件内置 3 套原创搞笑音效包，每套覆盖 13 个场景（轻点、洗牌、翻牌、下一位、确认、倒计时滴答、时间到、错杀平民、卧底出局、白板出局、平票重投、平民胜利、卧底胜利）："),
    ("ul", [
        "经典整活：沧桑长号「哇哇哇」、卡祖笛欢庆号角、鬼祟拨弦接「DUN DUN DUNNNN」，主打尴尬反差。",
        "街机 8-bit：红白机方波与三角波，Game Over 下行琶音、道具获得小号角，整局像在打老游戏。",
        "戏精大片：歌剧「噢～～」滑音、略跑调的皇家号角、弦乐半音爬升接定音鼓，浮夸戏剧感。",
    ]),
    ("p", "名场面反差设计：错杀平民播放长号哀嚎、Game Over 或歌剧滑音；卧底出局播放欠揍得意的小号角；白板出局播放疑惑泄气音；平票播放重投提示；平民胜利播放跑调欢庆号角与军鼓；卧底胜利播放鬼祟潜行接夸张揭晓。全部音效由项目自带的波形合成脚本原创生成，不含第三方采样。"),
    ("h2", "7.2 一键关闭与跳过"),
    ("p", "首页「搞笑音效」开关、「音效与关于」页右上角喇叭、看词页与投票页标题栏喇叭、平票与淘汰弹窗的操作按钮、以及结算页右上角喇叭，均可在任意时刻一键静音；关闭后全部音效立即停止且不再播放，开关状态持久化保存，随时可再次打开。"),
    ("h2", "7.3 切换、试听与自定义替换"),
    ("p", "在「音效与关于」页的「风格音效包」区，点击「试听」可试听该包的代表音效，点击「使用这套」立即全局切换（当前使用的音效包显示「使用中」标签与「正在使用」按钮）。在「场景音效」区可按场景逐个「试听」；点击文件夹图标调用系统文件选择器选择本地音频（支持 mp3、wav、ogg、m4a、aac、flac，单个不超过 3 MB）替换该场景音效，替换后标记「自定义」并显示来源文件名，点击回退图标可「恢复默认」，也可「清空全部自定义音效」。自定义音频保存在本机应用私有目录。"),
    ("h2", "7.4 关于与素材声明"),
    ("p", "页面底部「关于」卡片显示当前版本（如 v1.2.0（Build 3））、包名 com.mistydissipate.uncoveragent、Flutter 引擎版本、内置音效包与场景数量，以及素材声明：内置音效由本项目程序合成，等效 CC0，可自由使用、无需署名；若用户自行引入第三方素材需遵守对应许可，CC BY 素材需自行补充署名信息。"),

    ("h1", "8 词库管理与智能导入"),
    ("h2", "8.1 内置词库"),
    ("p", "软件内置 9 个主题词库：日常、简单易懂、大杂烩、美食江湖、荧幕世界、职场生存、奇趣自然、运动竞技、脑洞大开，共 511 组词对，分为 easy、normal、hard 三档难度，均可启用、停用、编辑或导出。每组词对为两个相近词语（如「牙刷 / 梳子」），随机抽中后平民与卧底分别看到其中一个。"),
    ("h2", "8.2 词库管理"),
    ("p", "从首页「管理词库」进入词库管理页，页面区分「官方词库」与「我的词库」：官方词库可编辑、导出 TOML 或停用；我的词库可编辑、导出、删除或启用。点击「新建词库」可手动新建空白词库，或进入「智能导入 / AI 出题」。被停用的词库不会出现在首页的词库选择列表中。"),
    ("h2", "8.3 手动新建与编辑"),
    ("p", "新建或编辑词库时可填写词库名称，并通过「添加词条」逐条录入平民词与卧底词；两个词不能为空且不能相同，保存时至少保留一个词条。编辑已有词库时可增删词条并查看词条总数。"),
    ("h2", "8.4 智能导入（AI 出题）"),
    ("p", "智能导入页提供「让 AI 帮你出题」的提示词模板：填写主题（如「露营」「大学宿舍」）与词对数量后点击「复制 AI 提示词」，把提示词发给豆包、元宝等 AI，再把 AI 的回答整段粘贴到「粘贴词库文本」输入框，点击「智能解析」。软件会自动忽略解释文字，识别每行「平民词 - 卧底词」、平民/卧底标签、Markdown 表格、JSON、TOML 等格式，自动去重并给出词对预览与未导入行数，确认词库名称后点击「导入到我的词库」即可入库。"),
    ("h2", "8.5 TOML 导入导出"),
    ("p", "词库管理页支持把当前词库导出为 TOML 文本并复制到剪贴板，便于备份与分享；也可粘贴符合格式（name 与 [[pairs]] 的 civilian、undercover 字段）的 TOML 文本导入为新词库。"),

    ("h1", "9 检查更新与问题反馈"),
    ("h2", "9.1 检查更新"),
    ("p", "首页右上角的更新图标为「前往发布页」（检查更新）：点击后在系统浏览器中打开项目的版本发布页，查看最新版本与更新说明。该功能仅在用户主动点击时联网，不会在后台自动请求。"),
    ("h2", "9.2 问题反馈"),
    ("p", "点击首页右上角的「反馈问题」打开反馈弹窗，选择问题类型（卡顿、崩溃、显示异常、其他）并填写描述，点击「发送问题日志」后，软件把最近的应用日志整理为邮件正文并调起系统邮件客户端，由用户确认后自行发送。若构建时未配置反馈邮箱，会提示通过应用商店页面反馈。"),

    ("h1", "10 常见问题"),
    ("table", ["问题", "解决方法"], [
        ["点击「开始游戏」提示未启用词库", "进入「管理词库」启用至少一个词库后重试"],
        ["音效没有声音", "检查首页「搞笑音效」开关与手机媒体音量；各页喇叭按钮可一键恢复"],
        ["想换回内置音效", "进入「音效与关于」→「场景音效」，点击对应场景的回退图标恢复默认，或「清空全部自定义音效」"],
        ["平票后如何处理", "在平票弹窗点击「重新投票」进入下一轮，本轮票数会清空"],
        ["忘记某位玩家的词", "投票页点击「忘词回看」，按住显示、松手隐藏（白板玩家没有词）"],
        ["担心别人看到自己的词", "看词前确认周围无人偷看；看完立即点击「我记住了，下一位」收起卡片"],
        ["换手机后设置与词库丢失", "当前版本数据仅保存在本机；可先导出 TOML 备份，在新设备通过智能导入或 TOML 导入恢复"],
        ["如何关闭出局公布身份", "首页关闭「出局后公布身份」开关，淘汰时不再揭晓身份，结算页统一公布"],
    ], [32, 68]),

    ("h1", "11 隐私与数据说明"),
    ("p", "本软件不收集、不上传任何个人信息，不含广告、统计、推送或第三方登录组件。所有设置项（人数、卧底数、规则开关、昵称、词库选择、音效开关与音效包）、自建词库、自定义音效文件均仅保存在本机应用私有目录。"),
    ("p", "应用仅在两种情况下使用网络或系统能力：一是用户主动点击「检查更新」时，通过 HTTPS 请求 GitHub Releases 公共接口读取最新版本信息并打开版本发布页；二是用户主动点击「发送问题日志」时，调用系统邮件客户端撰写邮件，由用户在邮件客户端中确认后发送。"),
    ("table", ["权限 / 能力", "用途"], [
        ["INTERNET（网络访问）", "仅用于检查更新：读取最新版本信息与打开版本发布页"],
        ["系统文件选择器", "仅在用户替换自定义音效时选择本地音频文件，不申请存储权限"],
        ["系统邮件客户端", "仅在用户发送问题反馈时调起，不静默发送"],
        ["本地存储", "保存设置、自建词库与自定义音效，不包含个人信息"],
    ], [30, 70]),

    ("h1", "12 版本信息"),
    ("table", ["项目", "内容"], [
        ["软件名称", "谁是卧底助手"],
        ["文档版本", "V1.0"],
        ["对应产品版本", "1.2.0（Android versionCode 2003 / iOS Build 3）"],
        ["支持平台", "Android 7.0 及以上（arm64-v8a）、iOS 13.0 及以上"],
        ["开发框架", "Flutter 3.41.9 / Dart 3.11.5"],
        ["编制日期", "2026 年 12 月"],
    ], [26, 74]),
    ("p", "版本历史：V1.0（对应产品 1.2.0）——深色霓虹界面与动效、9 个主题词库共 511 组词对与智能导入、3 套搞笑音效包与单场景自定义替换、首页常驻版本号与「音效与关于」页、检查更新与问题反馈、iOS（iPhone）适配。"),
]


def _render_block(block: tuple, data_i: int | None = None) -> str:
    attr = "" if data_i is None else f' data-i="{data_i}"'
    kind = block[0]
    if kind == "h1":
        return f'<div class="blk h1"{attr}><h1>{html.escape(block[1])}</h1></div>'
    if kind == "h2":
        return f'<div class="blk h2"{attr}><h2>{html.escape(block[1])}</h2></div>'
    if kind == "p":
        return f'<div class="blk p"{attr}><p>{html.escape(block[1])}</p></div>'
    if kind == "ul":
        items = "".join(f"<li>{html.escape(item)}</li>" for item in block[1])
        return f'<div class="blk ul"{attr}><ul>{items}</ul></div>'
    if kind == "note":
        return f'<div class="blk note"{attr}><div class="note-inner">{html.escape(block[1])}</div></div>'
    if kind == "img":
        _, name, caption = block
        src = (SHOT_DIR / name).resolve().as_uri()
        return (
            f'<div class="blk img"{attr}><div class="figure">'
            f'<img src="{src}" alt="{html.escape(caption)}">'
            f'<div class="cap">{html.escape(caption)}</div>'
            "</div></div>"
        )
    if kind == "table":
        _, header, rows, widths = block
        cols = "".join(f'<col style="width:{w}%">' for w in widths)
        th = "".join(f"<th>{html.escape(h)}</th>" for h in header)
        trs = "".join("<tr>" + "".join(f"<td>{html.escape(c)}</td>" for c in row) + "</tr>" for row in rows)
        return (
            f'<div class="blk table"{attr}><table><colgroup>' + cols + f"</colgroup><thead><tr>{th}</tr></thead>"
            f"<tbody>{trs}</tbody></table></div>"
        )
    raise ValueError(f"未知块类型: {kind}")


MANUAL_CSS = """
* { box-sizing: border-box; }
body { margin: 0; background: #fff; color: #1f2328; font-family: "Microsoft YaHei", "DengXian", "SimSun", sans-serif; }
.sheet { width: 170mm; }
.blk { width: 100%; }
h1 { margin: 0; padding: 0 0 3.2mm 0; font-size: 17pt; font-weight: 800; color: #10265c; letter-spacing: 0.5pt; }
.blk.h1 { border-bottom: 0.9pt solid #10265c; padding-bottom: 2.2mm; margin-bottom: 4.2mm; }
.blk.h1 h1 { padding: 0; border: 0; }
h2 { margin: 0; padding: 0 0 2.2mm 0; font-size: 12.5pt; font-weight: 700; color: #173b82; }
.blk.h2 { padding-top: 1.6mm; margin-bottom: 1.2mm; }
p { margin: 0; padding: 0 0 2.8mm 0; font-size: 10.5pt; line-height: 1.78; text-align: justify; }
ul { margin: 0; padding: 0 0 2.6mm 0; list-style: none; }
li { position: relative; padding: 0 0 1.6mm 5.2mm; font-size: 10.5pt; line-height: 1.7; text-align: justify; }
li::before { content: ""; position: absolute; left: 1.2mm; top: 2.35mm; width: 1.55mm; height: 1.55mm; background: #2a5bc4; border-radius: 0.3mm; }
.blk.img { text-align: center; padding: 1.2mm 0 4mm 0; }
.figure { display: inline-block; }
.figure img { display: block; width: 66mm; height: 117.33mm; border: 0.6pt solid #c9d2e3; border-radius: 2.2mm; }
.cap { padding-top: 1.8mm; font-size: 8.8pt; color: #5b6475; }
table { width: 100%; border-collapse: collapse; margin: 0 0 3.4mm 0; table-layout: fixed; }
th, td { border: 0.55pt solid #b7c1d6; padding: 1.6mm 2mm; font-size: 9.4pt; line-height: 1.55; text-align: left; vertical-align: top; word-break: break-word; }
th { background: #eaf0fb; color: #10265c; font-weight: 700; }
.blk.table { padding-top: 0.8mm; }
"""


def _px_to_mm(px: float) -> float:
    return px * 25.4 / 96.0


def paginate_manual(heights: dict[str, float], body_h_mm: float = 254.0) -> tuple[list[list[int]], dict[int, int]]:
    """按测量高度把块分配到各页；返回 (每页块索引列表, h1 块索引→页码)。"""
    pages: list[list[int]] = []
    cur: list[int] = []
    used = 0.0
    chapter_pages: dict[int, int] = {}
    n = len(MANUAL_BLOCKS)
    for i, block in enumerate(MANUAL_BLOCKS):
        h = heights[str(i)]
        kind = block[0]
        next_h = heights.get(str(i + 1), 0.0)
        if kind == "h1":
            if cur:
                pages.append(cur)
                cur, used = [], 0.0
            cur.append(i)
            used += h
            chapter_pages[i] = len(pages) + 1  # 正文第几页（从 1 开始），稍后加封面与目录的 2 页
            continue
        need = h
        # 标题与后续内容同页：标题后至少还能放下紧随的一个块（或至少 22mm 内容）
        if kind == "h2":
            need = h + min(next_h, 26.0)
        if used + need > body_h_mm and cur:
            pages.append(cur)
            cur, used = [], 0.0
        cur.append(i)
        used += h
    if cur:
        pages.append(cur)
    return pages, chapter_pages


def generate_manual_html(work: Path) -> tuple[Path, dict]:
    # ---- 第一遍：测量每个块的高度 ----
    measure_blocks = "".join(_render_block(b, data_i=i) for i, b in enumerate(MANUAL_BLOCKS))
    measure_html = f"""
<div class="sheet" id="sheet">{measure_blocks}</div>
<pre id="measurements"></pre>
<script>
(function () {{
  var out = {{}};
  document.querySelectorAll('#sheet .blk').forEach(function (el) {{
    var r = el.getBoundingClientRect();
    var cs = getComputedStyle(el);
    out[el.dataset.i] = r.height + parseFloat(cs.marginTop || '0') + parseFloat(cs.marginBottom || '0');
  }});
  document.getElementById('measurements').textContent = JSON.stringify(out);
}})();
</script>
"""
    measure_path = work / "manual_measure.html"
    write_html(measure_path, "measure", MANUAL_CSS, measure_html)
    raw = measure_heights(measure_path)
    heights = {k: _px_to_mm(v) for k, v in raw.items()}

    pages, chapter_pages = paginate_manual(heights)
    total_pages = len(pages) + 2  # 封面 + 目录

    # ---- 目录 ----
    toc_rows = []
    for i, block in enumerate(MANUAL_BLOCKS):
        if block[0] == "h1":
            page_no = chapter_pages[i] + 2
            title = html.escape(block[1])
            toc_rows.append(
                f'<div class="toc-item"><span class="toc-title">{title}</span>'
                f'<span class="toc-dots"></span><span class="toc-page">{page_no}</span></div>'
            )
    toc_html = (
        '<section class="page">'
        '<div class="toc-head">目　录</div>'
        '<div class="toc-list">' + "".join(toc_rows) + "</div>"
        f'<div class="ft">第 2 页 共 {total_pages} 页</div>'
        "</section>"
    )

    # ---- 封面 ----
    cover_html = f"""
<section class="page cover">
  <div class="cover-top">
    <div class="cover-kicker">聚 会 桌 游 · 主 持 助 手</div>
    <div class="cover-title">{SOFTWARE_NAME}</div>
    <div class="cover-sub">用户操作手册</div>
    <div class="cover-en">User Manual</div>
  </div>
  <div class="cover-art">
    <div class="cover-card c1"><div class="cc-role">平民</div><div class="cc-word">牙刷</div></div>
    <div class="cover-card c2"><div class="cc-role">卧底</div><div class="cc-word">梳子</div></div>
  </div>
  <div class="cover-meta">
    <div class="meta-row"><span class="meta-label">软件名称</span><span class="meta-value">{SOFTWARE_NAME}</span></div>
    <div class="meta-row"><span class="meta-label">文档版本</span><span class="meta-value">{SOFTWARE_VERSION}</span></div>
    <div class="meta-row"><span class="meta-label">对应产品版本</span><span class="meta-value">{PRODUCT_VERSION}</span></div>
    <div class="meta-row"><span class="meta-label">编制日期</span><span class="meta-value">{BUILD_DATE}</span></div>
  </div>
</section>
"""

    # ---- 正文页 ----
    body_pages_html = []
    for p_idx, blocks in enumerate(pages):
        page_no = p_idx + 3
        content = "".join(_render_block(MANUAL_BLOCKS[i]) for i in blocks)
        body_pages_html.append(
            '<section class="page">'
            f'<div class="hd"><span>{SOFTWARE_NAME} {SOFTWARE_VERSION}</span><span>用户操作手册</span></div>'
            f'<div class="body">{content}</div>'
            f'<div class="ft">第 {page_no} 页 共 {total_pages} 页</div>'
            "</section>"
        )

    manual_page_css = BASE_CSS + MANUAL_CSS + f"""
.hd {{
  position: absolute; left: 20mm; right: 20mm; top: 10mm; height: 6mm;
  display: flex; justify-content: space-between; align-items: center;
  font-size: 8.2pt; color: #555; border-bottom: 0.5pt solid #9aa4b8; padding-bottom: 1.2mm;
}}
.body {{ position: absolute; left: 20mm; top: 22mm; width: 170mm; height: 254mm; overflow: hidden; }}
.ft {{ position: absolute; left: 0; right: 0; bottom: 8mm; text-align: center; font-size: 8.5pt; color: #333; }}
/* 封面 */
.cover {{ background: linear-gradient(160deg, #0b1020 0%, #141d3f 55%, #1d2750 100%); color: #f5f7ff; }}
.cover-top {{ position: absolute; left: 24mm; top: 36mm; right: 24mm; }}
.cover-kicker {{ font-size: 9.5pt; letter-spacing: 2pt; color: #7fd6e2; }}
.cover-title {{ margin-top: 9mm; font-size: 38pt; font-weight: 800; letter-spacing: 1.5pt; }}
.cover-sub {{ margin-top: 3.5mm; font-size: 21pt; font-weight: 600; color: #ffc857; letter-spacing: 2pt; }}
.cover-en {{ margin-top: 2mm; font-size: 10.5pt; letter-spacing: 2.5pt; color: #9aa6c8; text-transform: uppercase; }}
.cover-art {{ position: absolute; left: 24mm; right: 24mm; top: 128mm; height: 50mm; }}
.cover-card {{ position: absolute; width: 46mm; height: 60mm; border-radius: 4mm; padding: 6mm 5mm; color: #fff; }}
.cover-card.c1 {{ left: 4mm; top: 0; background: linear-gradient(160deg, #1e7f6c, #12405a); border: 0.8pt solid #3ddc97; transform: rotate(-5deg); }}
.cover-card.c2 {{ left: 72mm; top: 6mm; background: linear-gradient(160deg, #7a2440, #3a1630); border: 0.8pt solid #ff5c7a; transform: rotate(4deg); }}
.cc-role {{ font-size: 9pt; letter-spacing: 1pt; opacity: 0.85; }}
.cc-word {{ margin-top: 6mm; font-size: 26pt; font-weight: 800; letter-spacing: 2pt; }}
.cover-meta {{ position: absolute; left: 24mm; right: 24mm; bottom: 30mm; border-top: 0.6pt solid rgba(255,255,255,0.28); padding-top: 7mm; }}
.meta-row {{ display: flex; font-size: 11pt; line-height: 2.05; }}
.meta-label {{ width: 34mm; color: #9aa6c8; }}
.meta-value {{ color: #f5f7ff; }}
/* 目录 */
.toc-head {{ position: absolute; left: 20mm; top: 26mm; font-size: 19pt; font-weight: 800; color: #10265c; letter-spacing: 3pt; }}
.toc-list {{ position: absolute; left: 22mm; right: 22mm; top: 44mm; }}
.toc-item {{ display: flex; align-items: baseline; font-size: 11.5pt; line-height: 2.25; color: #1f2328; }}
.toc-title {{ white-space: nowrap; }}
.toc-dots {{ flex: 1; border-bottom: 0.6pt dotted #8a94a8; margin: 0 2mm 1.1mm 2mm; }}
.toc-page {{ width: 10mm; text-align: right; color: #333; }}
"""
    work_html = work / "manual.html"
    write_html(work_html, f"{SOFTWARE_NAME} {SOFTWARE_VERSION} 用户操作手册", manual_page_css, cover_html + toc_html + "".join(body_pages_html))
    return work_html, {
        "total_pages": total_pages,
        "body_pages": len(pages),
        "chapters": len(chapter_pages),
        "max_body_height_mm": max(sum(heights[str(i)] for i in b) for b in pages),
    }


def generate_manual_pdf(out_path: Path) -> dict:
    work = ROOT / "build" / "copyright_tmp"
    work.mkdir(parents=True, exist_ok=True)
    html_path, meta = generate_manual_html(work)
    pdf_pages = html_to_pdf(html_path, out_path)
    meta.update({"pdf_pages": pdf_pages, "pdf_bytes": out_path.stat().st_size})
    return meta


def main() -> int:
    target = sys.argv[1] if len(sys.argv) > 1 else "all"
    if not SHOT_DIR.exists() or not list(SHOT_DIR.glob("*.png")):
        print(f"缺少截图：{SHOT_DIR}，请先运行 tool/screenshot/capture_screens_test.dart --update-goldens 与 tool/optimize_screenshots.py")
        return 1
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    if target in ("all", "program"):
        stats = generate_program_pdf(PROGRAM_PDF)
        print("程序鉴别材料:", json.dumps(stats, ensure_ascii=False))
        print(f"  → {PROGRAM_PDF}（{stats['pdf_bytes']:,} 字节，{stats['pdf_pages']} 页）")
        if stats["pdf_pages"] != stats["submitted_pages"]:
            print(f"  ⚠️ 页数不一致：应为 {stats['submitted_pages']}，实际 {stats['pdf_pages']}")
            return 1
    if target in ("all", "manual"):
        meta = generate_manual_pdf(MANUAL_PDF)
        print("文档鉴别材料:", json.dumps(meta, ensure_ascii=False))
        print(f"  → {MANUAL_PDF}（{meta['pdf_bytes']:,} 字节，{meta['pdf_pages']} 页）")
        if meta["pdf_pages"] != meta["total_pages"]:
            print(f"  ⚠️ 页数不一致：应为 {meta['total_pages']}，实际 {meta['pdf_pages']}")
            return 1
    print("完成")
    return 0


if __name__ == "__main__":
    sys.exit(main())
