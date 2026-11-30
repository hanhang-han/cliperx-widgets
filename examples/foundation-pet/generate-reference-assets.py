#!/usr/bin/env python3
"""Generate original MIT reference graphics for the G1A SDK examples.

Uses only the Python standard library. Output is package-owned PNG data, not a
runtime dependency or a user-provided photograph.
"""
from pathlib import Path
import base64
import json
import math
import struct
import zlib


def rgba(value):
    return tuple(int(value[index:index + 2], 16) for index in (1, 3, 5)) + (255,)


def png(width, height, pixels):
    def chunk(name, data):
        return struct.pack('>I', len(data)) + name + data + struct.pack('>I', zlib.crc32(name + data) & 0xffffffff)
    rows = b''.join(b'\x00' + bytes(channel for pixel in pixels[y * width:(y + 1) * width] for channel in pixel) for y in range(height))
    return b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', width, height, 8, 6, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(rows, 9)) + chunk(b'IEND', b'')


def cat_frame(frame):
    size = 32
    pixels = [(0, 0, 0, 0)] * (size * size)
    colors = {key: rgba(value) for key, value in {
        'outline': '#634631', 'fur': '#D99A55', 'light': '#F3D9AA',
        'shade': '#BB793F', 'nose': '#B77867', 'ground': '#D8C9AF', 'eye': '#3D332A'
    }.items()}

    def rectangle(x0, y0, x1, y1, color):
        for y in range(max(0, y0), min(size, y1)):
            for x in range(max(0, x0), min(size, x1)):
                pixels[y * size + x] = colors[color]

    rectangle(6, 27, 27, 28, 'ground')
    # Tail position is the main frame-to-frame motion; the face also blinks.
    tail_y = [20, 18, 22, 19][frame]
    rectangle(21, 22, 26, 26, 'outline')
    rectangle(24, tail_y, 28, 24, 'outline')
    rectangle(25, tail_y, 27, 24, 'fur')
    rectangle(8, 15, 23, 27, 'outline')
    rectangle(9, 16, 22, 26, 'fur')
    rectangle(11, 18, 18, 26, 'light')
    rectangle(8, 24, 13, 27, 'shade')
    rectangle(18, 24, 23, 27, 'shade')
    # Stepped ears and a small square face keep the art legible at low resolution.
    rectangle(7, 5, 10, 10, 'outline')
    rectangle(8, 4, 10, 7, 'outline')
    rectangle(20, 5, 23, 10, 'outline')
    rectangle(20, 4, 22, 7, 'outline')
    rectangle(8, 6, 10, 10, 'fur')
    rectangle(20, 6, 22, 10, 'fur')
    rectangle(7, 8, 23, 18, 'outline')
    rectangle(8, 8, 22, 17, 'fur')
    rectangle(10, 14, 20, 17, 'light')
    rectangle(14, 8, 16, 11, 'shade')
    rectangle(11, 8, 13, 10, 'shade')
    rectangle(17, 8, 19, 10, 'shade')
    if frame in (1, 2):
        rectangle(10, 12, 13, 13, 'eye')
        rectangle(17, 12, 20, 13, 'eye')
    else:
        rectangle(11, 11, 13, 13, 'eye')
        rectangle(17, 11 if frame == 0 else 12, 19, 13, 'eye')
    rectangle(14, 13, 16, 14, 'nose')
    rectangle(14, 14, 15, 15, 'eye')
    rectangle(5, 13, 9, 14, 'shade')
    rectangle(21, 13, 25, 14, 'shade')
    return pixels


def landscape():
    width, height = 128, 72
    top, bottom = rgba('#F6E6C6'), rgba('#DDE7CD')
    pixels = []
    for y in range(height):
        ratio = y / (height - 1)
        base = tuple(round(top[index] * (1 - ratio) + bottom[index] * ratio) for index in range(4))
        for x in range(width):
            color = base
            if math.hypot(x - 100, y - 18) <= 10:
                color = rgba('#E7C78A')
            far = 41 + 7 * math.sin(x / 18)
            near = 53 + 8 * math.sin((x + 22) / 23)
            if y > far:
                color = rgba('#95AA88')
            if y > near:
                color = rgba('#65866E')
            if y > 47 and abs(x - (84 - (y - 47) * 1.8)) < (y - 43) * 0.19:
                color = rgba('#E9DBB9')
            pixels.append(color)
    return png(width, height, pixels)


def save_assets(directory, key, data, filename):
    directory.mkdir(parents=True, exist_ok=True)
    (directory / filename).write_bytes(data)
    value = {key: 'data:image/png;base64,' + base64.b64encode(data).decode('ascii')}
    (directory / 'assets.json').write_text(json.dumps(value, indent=2) + '\n')


if __name__ == '__main__':
    pet = Path(__file__).resolve().parent
    frames = [cat_frame(index) for index in range(4)]
    atlas = [pixel for y in range(32) for frame in frames for pixel in frame[y * 32:(y + 1) * 32]]
    save_assets(pet, 'cat', png(128, 32, atlas), 'cat-atlas.png')
    save_assets(pet.parent / 'foundation-gallery', 'landscape', landscape(), 'landscape.png')
    print('Generated original cat-atlas.png and landscape.png, with embedded package assets.')
