#!/usr/bin/env python3
"""从应用图标（1024×1024 RGB PNG）生成 512×512 直角、不透明底、RGB 的商店图标。

用法（在仓库根目录执行）：
    python tool/make_store_icon.py

输入：ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png
输出：docs/store/ic_launcher_512.png（512×512，8-bit RGB，无 Alpha）

只用标准库（zlib/struct），不依赖 Pillow；采用 2×2 均值缩放。
"""
import os
import struct
import zlib

SRC = os.path.join('ios', 'Runner', 'Assets.xcassets', 'AppIcon.appiconset', 'Icon-App-1024x1024@1x.png')
DST = os.path.join('docs', 'store', 'ic_launcher_512.png')


def read_png_rgb(path):
    """读取 8-bit RGB、非隔行 PNG，返回 (w, h, [每行 RGB 字节])。"""
    d = open(path, 'rb').read()
    assert d[:8] == b'\x89PNG\r\n\x1a\n', '不是 PNG 文件'
    i, idat = 8, b''
    w = h = bd = ct = il = None
    while i < len(d):
        ln, = struct.unpack('>I', d[i:i + 4])
        typ = d[i + 4:i + 8]
        data = d[i + 8:i + 8 + ln]
        i += 12 + ln
        if typ == b'IHDR':
            w, h, bd, ct, _, _, il = struct.unpack('>IIBBBBB', data)
        elif typ == b'IDAT':
            idat += data
        elif typ == b'IEND':
            break
    assert bd == 8 and ct == 2 and il == 0, f'仅支持 8-bit RGB 非隔行 PNG，实际 bd={bd} ct={ct} il={il}'
    raw = zlib.decompress(idat)
    bpp, stride = 3, w * 3
    rows, prev, pos = [], bytearray(stride), 0
    for _ in range(h):
        f = raw[pos]
        pos += 1
        line = bytearray(raw[pos:pos + stride])
        pos += stride
        if f == 1:
            for x in range(bpp, stride):
                line[x] = (line[x] + line[x - bpp]) & 255
        elif f == 2:
            for x in range(stride):
                line[x] = (line[x] + prev[x]) & 255
        elif f == 3:
            for x in range(stride):
                line[x] = (line[x] + ((line[x - bpp] if x >= bpp else 0) + prev[x]) // 2) & 255
        elif f == 4:
            for x in range(stride):
                a = line[x - bpp] if x >= bpp else 0
                b = prev[x]
                c = prev[x - bpp] if x >= bpp else 0
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pr = a if pa <= pb and pa <= pc else (b if pb <= pc else c)
                line[x] = (line[x] + pr) & 255
        rows.append(line)
        prev = line
    return w, h, rows


def write_png_rgb(path, w, h, rows):
    """写出 8-bit RGB PNG（filter=0）。"""
    out = bytearray()
    for y in range(h):
        out.append(0)
        out += rows[y]
    comp = zlib.compress(bytes(out), 9)

    def chunk(typ, data):
        return struct.pack('>I', len(data)) + typ + data + struct.pack('>I', zlib.crc32(typ + data) & 0xffffffff)

    png = (b'\x89PNG\r\n\x1a\n'
           + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0))
           + chunk(b'IDAT', comp)
           + chunk(b'IEND', b''))
    with open(path, 'wb') as f:
        f.write(png)


def main():
    w, h, rows = read_png_rgb(SRC)
    assert (w, h) == (1024, 1024), f'期望 1024×1024 输入，实际 {w}×{h}'
    size = 512
    out = []
    for y in range(size):
        r0, r1 = rows[2 * y], rows[2 * y + 1]
        line = bytearray(size * 3)
        for x in range(size):
            x0 = 6 * x
            for c in range(3):
                line[3 * x + c] = (r0[x0 + c] + r0[x0 + 3 + c] + r1[x0 + c] + r1[x0 + 3 + c] + 2) // 4
        out.append(line)
    os.makedirs(os.path.dirname(DST), exist_ok=True)
    write_png_rgb(DST, size, size, out)
    print(f'已生成 {DST}（{size}×{size} RGB，{os.path.getsize(DST)} 字节）')


if __name__ == '__main__':
    main()
