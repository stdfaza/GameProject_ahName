"""Membangun sprite sheet animasi monster dari frame asli pack
"16 Fire Monsters" (Sassion) dan menulis ulang assets/frames/*.tres.

Pembagian frame (sama untuk semua monster di pack):
  2-8   spawn   (bara berkumpul membentuk tubuh)
  9-40  idle    (dipakai sebagai animasi "default")
  41-50 attack
  61-77 special (aksi khusus, misalnya Lantern membesar sebelum meledak)
  78-87 death   (tubuh terbakar lalu hancur jadi bara)

Jalankan dari root project:  python3 tools/build_monster_sheets.py
"""
import os
import sys
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PACK = os.path.join(ROOT, "assets", "fire_monsters", "16 Fire Monster Set")
OUT_DIR = os.path.join(ROOT, "assets", "monsters", "anim")
FRAMES_DIR = os.path.join(ROOT, "assets", "frames")
FX_DIR = os.path.join(ROOT, "assets", "fx")

# Varian yang dicocokkan dengan sprite sheet lama (identik piksel per piksel).
MONSTERS = {
    "devil": ("Devil", "Fire_Devil"),
    "crab": ("Crab", "Fire_Crab"),
    "golem": ("Golem", "Fire_Gollem"),
    "ghost": ("FireGhost", "FireGhost"),
    "lantern": ("Lantern", "Lantern"),
    "magma": ("Magma", "Fire_Magma"),
    "dragon": ("Dragons", "LARGE_Dragon"),
    "elemental": ("Fire Elemental", "Fire_Elemental"),
    "flower": ("FireFlower", "Fire_Flower"),
    "hound": ("Hound", "Hound"),
}

# nama animasi: (daftar frame, fps, loop)
ANIMS = [
    ("default", list(range(9, 41, 2)), 9.0, True),
    ("spawn", list(range(2, 9)), 12.0, False),
    ("attack", list(range(41, 51)), 18.0, False),
    ("special", list(range(61, 78)), 16.0, False),
    ("death", list(range(78, 88)), 14.0, False),
]

CELL = 64
COLS = 10


def build_monster(key, folder, prefix):
    seq = []
    for _, frames, _, _ in ANIMS:
        seq.extend(frames)
    rows = (len(seq) + COLS - 1) // COLS
    sheet = Image.new("RGBA", (COLS * CELL, rows * CELL), (0, 0, 0, 0))
    for i, f in enumerate(seq):
        im = Image.open(os.path.join(PACK, folder, f"{prefix}{f}.PNG")).convert("RGBA")
        sheet.paste(im, ((i % COLS) * CELL, (i // COLS) * CELL))
    sheet.save(os.path.join(OUT_DIR, f"{key}_anim.png"))

    # Tulis SpriteFrames (.tres)
    subs = []
    anim_blocks = []
    idx = 0
    for name, frames, fps, loop in ANIMS:
        frame_entries = []
        for _ in frames:
            x = (idx % COLS) * CELL
            y = (idx // COLS) * CELL
            subs.append(
                f'[sub_resource type="AtlasTexture" id="A_{idx}"]\n'
                f'atlas = ExtResource("1_tex")\n'
                f"region = Rect2({x}, {y}, {CELL}, {CELL})\n"
            )
            frame_entries.append(
                '{\n"duration": 1.0,\n"texture": SubResource("A_%d")\n}' % idx
            )
            idx += 1
        anim_blocks.append(
            "{\n\"frames\": [%s],\n\"loop\": %s,\n\"name\": &\"%s\",\n\"speed\": %.1f\n}"
            % (", ".join(frame_entries), "true" if loop else "false", name, fps)
        )
    tres = (
        f'[gd_resource type="SpriteFrames" load_steps={idx + 2} format=3]\n\n'
        f'[ext_resource type="Texture2D" path="res://assets/monsters/anim/{key}_anim.png" id="1_tex"]\n\n'
        + "\n".join(subs)
        + "\n[resource]\nanimations = ["
        + ", ".join(anim_blocks)
        + "]\n"
    )
    with open(os.path.join(FRAMES_DIR, f"{key}_frames.tres"), "w") as fh:
        fh.write(tres)
    return idx


def build_fx():
    # Muzzle flash: api dari frame Lantern 43-45, bagian lentera dibuang.
    flames = []
    for f in (43, 44):
        im = Image.open(os.path.join(PACK, "Lantern", f"Lantern{f}.PNG")).convert("RGBA")
        px = im.load()
        # buang piksel gelap (badan lentera) supaya yang tersisa hanya api
        for y in range(im.height):
            for x in range(im.width):
                r, g, b, a = px[x, y]
                if a > 0 and (r + g + b) < 260:
                    px[x, y] = (0, 0, 0, 0)
        bbox = im.getbbox()
        flames.append(im.crop(bbox))
    w = max(f.width for f in flames)
    h = max(f.height for f in flames)
    strip = Image.new("RGBA", (w * len(flames), h), (0, 0, 0, 0))
    for i, f in enumerate(flames):
        strip.paste(f, (i * w + (w - f.width) // 2, h - f.height))
    strip.save(os.path.join(FX_DIR, "muzzle_flash.png"))
    return w, h


if __name__ == "__main__":
    os.makedirs(OUT_DIR, exist_ok=True)
    os.makedirs(FX_DIR, exist_ok=True)
    for key, (folder, prefix) in MONSTERS.items():
        n = build_monster(key, folder, prefix)
        print(f"{key:10s} {n} frame")
    print("muzzle flash frame size:", build_fx())
