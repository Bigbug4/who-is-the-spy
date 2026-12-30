# -*- coding: utf-8 -*-
"""把截图测试产出的 golden PNG（RGBA）优化为 OPPO 商店要求的 PNG（RGB、< 1M、1080×1920）。

用法：
    python tool/optimize_screenshots.py

输入：tool/screenshot/goldens/*.png（由 tool/screenshot/capture_screens_test.dart 生成）
输出：docs/store/screenshots/*.png（1080×1920、8 位 RGB、无 Alpha 通道）

纯标准库实现：解码 PNG → 去掉全不透明的 Alpha 通道 → 逐行自适应滤波（None/Sub/Up/Avg/Paeth）
→ zlib 最高压缩级别重编码，不依赖 Pillow / ImageMagick。
"""

from __future__ import annotations

import struct
import sys
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC_DIR = ROOT / "tool" / "screenshot" / "goldens"
OUT_DIR = ROOT / "docs" / "store" / "screenshots"

# 按商店上传顺序命名（01 首页 → 05 结算）
RENAME = {
    "01_setup": "01_设置页.png",
    "02_host_reveal": "02_看词页.png",
    "03_vote": "03_投票页.png",
    "04_sound_settings": "04_音效与关于.png",
    "05_result": "05_结算页.png",
}

LIMIT_BYTES = 1000 * 1000  # OPPO 要求每张 < 1M，留一点余量
EXPECTED_SIZE = (1080, 1920)


def read_png(path: Path):
    """解码 8 位非隔行 PNG（颜色类型 2=RGB / 6=RGBA），返回 (w, h, rows, channels)。"""
    data = path.read_bytes()
    assert data[:8] == b"\x89PNG\r\n\x1a\n", f"{path} 不是 PNG"
    pos = 8
    idat = bytearray()
    w = h = bit_depth = color_type = interlace = 0
    while pos < len(data):
        (length,) = struct.unpack(">I", data[pos:pos + 4])
        chunk_type = data[pos + 4:pos + 8]
        payload = data[pos + 8:pos + 8 + length]
        pos += 12 + length
        if chunk_type == b"IHDR":
            w, h, bit_depth, color_type, _comp, _flt, interlace = struct.unpack(">IIBBBBB", payload)
        elif chunk_type == b"IDAT":
            idat += payload
        elif chunk_type == b"IEND":
            break
    assert bit_depth == 8 and interlace == 0 and color_type in (2, 6), (bit_depth, color_type, interlace)
    channels = 3 if color_type == 2 else 4
    bpp = channels
    stride = w * bpp
    raw = zlib.decompress(bytes(idat))
    rows = []
    prev = bytearray(stride)
    offset = 0
    for _y in range(h):
        filter_type = raw[offset]
        offset += 1
        line = bytearray(raw[offset:offset + stride])
        offset += stride
        if filter_type == 1:  # Sub
            for x in range(bpp, stride):
                line[x] = (line[x] + line[x - bpp]) & 0xFF
        elif filter_type == 2:  # Up
            for x in range(stride):
                line[x] = (line[x] + prev[x]) & 0xFF
        elif filter_type == 3:  # Average
            for x in range(stride):
                left = line[x - bpp] if x >= bpp else 0
                line[x] = (line[x] + ((left + prev[x]) >> 1)) & 0xFF
        elif filter_type == 4:  # Paeth
            for x in range(stride):
                a = line[x - bpp] if x >= bpp else 0
                b = prev[x]
                c = prev[x - bpp] if x >= bpp else 0
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pred = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                line[x] = (line[x] + pred) & 0xFF
        elif filter_type != 0:
            raise ValueError(f"未知 PNG 行滤波类型: {filter_type}")
        rows.append(line)
        prev = line
    return w, h, rows, channels


def drop_alpha(rows, w: int) -> list[bytearray]:
    """去掉 Alpha 通道；若存在半透明像素则直接报错（截图应为全不透明）。"""
    out = []
    for row in rows:
        rgb = bytearray(w * 3)
        for x in range(w):
            a = row[x * 4 + 3]
            if a != 255:
                raise ValueError(f"第 {len(out) + 1} 行第 {x} 列存在半透明像素 alpha={a}，无法直接去 Alpha")
            rgb[x * 3:x * 3 + 3] = row[x * 4:x * 4 + 3]
        out.append(rgb)
    return out


def _paeth(a: int, b: int, c: int) -> int:
    p = a + b - c
    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    if pb <= pc:
        return b
    return c


def _filter_row(row: bytearray, prev: bytearray, bpp: int, ftype: int) -> bytearray:
    n = len(row)
    out = bytearray(n)
    if ftype == 0:
        out[:] = row
    elif ftype == 1:
        for x in range(n):
            out[x] = (row[x] - (row[x - bpp] if x >= bpp else 0)) & 0xFF
    elif ftype == 2:
        for x in range(n):
            out[x] = (row[x] - prev[x]) & 0xFF
    elif ftype == 3:
        for x in range(n):
            left = row[x - bpp] if x >= bpp else 0
            out[x] = (row[x] - ((left + prev[x]) >> 1)) & 0xFF
    else:  # 4 Paeth
        for x in range(n):
            a = row[x - bpp] if x >= bpp else 0
            b = prev[x]
            c = prev[x - bpp] if x >= bpp else 0
            out[x] = (row[x] - _paeth(a, b, c)) & 0xFF
    return out


def _score(buf: bytearray) -> int:
    """滤波效果启发式：把字节视为有符号数求绝对值和，越小越好压缩。"""
    total = 0
    for v in buf:
        total += v if v < 128 else 256 - v
    return total


def write_png_rgb(path: Path, w: int, h: int, rows: list[bytearray], fixed_filter: int | None = None) -> None:
    bpp = 3
    prev = bytearray(w * bpp)
    stream = bytearray()
    for row in rows:
        if fixed_filter is None:
            best_type, best_buf, best_score = 0, row, None
            for ftype in (1, 2, 4):
                buf = _filter_row(row, prev, bpp, ftype)
                score = _score(buf)
                if best_score is None or score < best_score:
                    best_type, best_buf, best_score = ftype, buf, score
            # 与不过滤比较
            if _score(row) <= best_score:
                best_type, best_buf = 0, bytearray(row)
        else:
            best_type = fixed_filter
            best_buf = _filter_row(row, prev, bpp, best_type)
        stream.append(best_type)
        stream += best_buf
        prev = row

    compressed = zlib.compress(bytes(stream), 9)

    def chunk(ctype: bytes, payload: bytes) -> bytes:
        return struct.pack(">I", len(payload)) + ctype + payload + struct.pack(">I", zlib.crc32(ctype + payload) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", compressed)
    png += chunk(b"IEND", b"")
    path.write_bytes(png)


def _median_cut_palette(rows: list[bytearray], w: int, h: int, palette_size: int = 256):
    """对 RGB 像素做直方图（5-5-5 量化）后中位切分，返回 (palette, lookup)。

    lookup 是 32768 长度的表：5-5-5 颜色桶 → 最近的调色板索引。
    """
    hist = [[0] * 8 for _ in range(1 << 15)]  # 每个桶累计 (count, sum_r, sum_g, sum_b, ...) 用列表
    # 用更省内存的方式：count 数组 + 三通道累加数组
    counts = [0] * (1 << 15)
    sum_r = [0] * (1 << 15)
    sum_g = [0] * (1 << 15)
    sum_b = [0] * (1 << 15)
    for row in rows:
        for x in range(w):
            r = row[x * 3]
            g = row[x * 3 + 1]
            b = row[x * 3 + 2]
            idx = ((r >> 3) << 10) | ((g >> 3) << 5) | (b >> 3)
            counts[idx] += 1
            sum_r[idx] += r
            sum_g[idx] += g
            sum_b[idx] += b

    bins = [i for i in range(1 << 15) if counts[i] > 0]

    def box_stats(box):
        n = sr = sg = sb = 0
        for i in box:
            c = counts[i]
            n += c
            sr += sum_r[i]
            sg += sum_g[i]
            sb += sum_b[i]
        return n, sr, sg, sb

    def box_range(box):
        rs = [((i >> 10) & 31) for i in box]
        gs = [((i >> 5) & 31) for i in box]
        bs = [(i & 31) for i in box]
        return max(rs) - min(rs), max(gs) - min(gs), max(bs) - min(bs), max(max(rs) - min(rs), max(gs) - min(gs), max(bs) - min(bs))

    boxes = [bins]
    while len(boxes) < palette_size:
        # 选「范围最大 × 像素数」的盒子拆分
        best_i = -1
        best_key = -1
        for i, box in enumerate(boxes):
            if len(box) < 2:
                continue
            dr, dg, db, dmax = box_range(box)
            if dmax == 0:
                continue
            n = sum(counts[k] for k in box)
            key = dmax * n
            if key > best_key:
                best_key = key
                best_i = i
        if best_i < 0:
            break
        box = boxes.pop(best_i)
        dr, dg, db, _ = box_range(box)
        # 按最大跨度通道排序后从中间切
        if dr >= dg and dr >= db:
            axis_shift, mask = 10, 31
        elif dg >= db:
            axis_shift, mask = 5, 31
        else:
            axis_shift, mask = 0, 31
        box.sort(key=lambda i: (i >> axis_shift) & mask)
        # 按像素数加权取中位切分点
        total = sum(counts[k] for k in box)
        acc = 0
        cut = len(box) // 2
        for j, k in enumerate(box):
            acc += counts[k]
            if acc >= total / 2:
                cut = j
                break
        cut = max(1, min(len(box) - 1, cut))
        boxes.append(box[:cut])
        boxes.append(box[cut:])

    palette = []
    for box in boxes:
        n, sr, sg, sb = box_stats(box)
        palette.append((sr // n, sg // n, sb // n))
    while len(palette) < palette_size:
        palette.append(palette[-1] if palette else (0, 0, 0))

    # 5-5-5 → 最近调色板索引（8 位中心值比较，误差足够小）
    lookup = bytearray(1 << 15)
    for idx in range(1 << 15):
        r = (((idx >> 10) & 31) << 3) | 4
        g = (((idx >> 5) & 31) << 3) | 4
        b = ((idx & 31) << 3) | 4
        best_j = 0
        best_d = 1 << 30
        for j, (pr, pg, pb) in enumerate(palette):
            dr = r - pr
            dg = g - pg
            db = b - pb
            d = dr * dr + dg * dg + db * db
            if d < best_d:
                best_d = d
                best_j = j
                if d == 0:
                    break
        lookup[idx] = best_j
    return palette, lookup


_BAYER4 = (
    (0, 8, 2, 10),
    (12, 4, 14, 6),
    (3, 11, 1, 9),
    (15, 7, 13, 5),
)


def write_png_palette(path: Path, w: int, h: int, rows: list[bytearray], palette, lookup) -> None:
    """把 RGB 行量化写入 256 色调色板 PNG（颜色类型 3），带 4×4 有序抖动减轻渐变色带。"""
    indices = bytearray(w * h)
    pos = 0
    for y, row in enumerate(rows):
        bayer_row = _BAYER4[y & 3]
        for x in range(w):
            # 抖动幅度 ±4（对应 5-5-5 桶 8 的半个步长），再裁剪到 0..255
            d = (bayer_row[x & 3] - 7) // 2
            r = row[x * 3] + d
            g = row[x * 3 + 1] + d
            b = row[x * 3 + 2] + d
            r = 0 if r < 0 else (255 if r > 255 else r)
            g = 0 if g < 0 else (255 if g > 255 else g)
            b = 0 if b < 0 else (255 if b > 255 else b)
            indices[pos] = lookup[((r >> 3) << 10) | ((g >> 3) << 5) | (b >> 3)]
            pos += 1

    raw = bytearray((w + 1) * h)
    for y in range(h):
        raw[y * (w + 1)] = 0
        raw[y * (w + 1) + 1:(y + 1) * (w + 1)] = indices[y * w:(y + 1) * w]
    compressed = zlib.compress(bytes(raw), 9)
    plte = bytearray()
    for r, g, b in palette:
        plte += bytes((r, g, b))

    def chunk(ctype: bytes, payload: bytes) -> bytes:
        return struct.pack(">I", len(payload)) + ctype + payload + struct.pack(">I", zlib.crc32(ctype + payload) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 3, 0, 0, 0))
    png += chunk(b"PLTE", bytes(plte))
    png += chunk(b"IDAT", compressed)
    png += chunk(b"IEND", b"")
    path.write_bytes(png)


def main() -> int:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    sources = sorted(SRC_DIR.glob("*.png"))
    filters = set(sys.argv[1:])
    if filters:
        sources = [s for s in sources if s.stem in filters or s.name in filters]
    if not sources:
        print(f"未找到 golden 截图：{SRC_DIR}，请先运行 flutter test tool/screenshot/capture_screens_test.dart --update-goldens")
        return 1
    failed = []
    for src in sources:
        out_name = RENAME.get(src.stem, src.name)
        out_path = OUT_DIR / out_name
        w, h, rows, channels = read_png(src)
        if (w, h) != EXPECTED_SIZE:
            failed.append((out_name, f"尺寸 {w}×{h} 不是 1080×1920"))
            continue
        if channels == 4:
            rows = drop_alpha(rows, w)
        write_png_rgb(out_path, w, h, rows)
        size = out_path.stat().st_size
        mode = "RGB"
        if size >= LIMIT_BYTES:
            # 真彩色压不到 1M 以内时退化为 256 色调色板 + 有序抖动（视觉几乎无损，体积约减半）
            palette, lookup = _median_cut_palette(rows, w, h)
            write_png_palette(out_path, w, h, rows, palette, lookup)
            size = out_path.stat().st_size
            mode = "256 色调色板 + 抖动"
        ok = size < LIMIT_BYTES
        print(f"{'OK ' if ok else 'BIG'} {out_name}: {w}×{h} {mode}, {size:,} 字节（{size / 1024:.0f} KB）")
        if not ok:
            failed.append((out_name, f"{size:,} 字节，超过 1M"))
    if failed:
        print("以下文件不满足商店要求：")
        for name, reason in failed:
            print(f"  - {name}: {reason}")
        return 1
    print(f"全部 {len(sources)} 张已输出到 {OUT_DIR}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
